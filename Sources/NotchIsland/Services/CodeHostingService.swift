import AppKit

/// GitHub pull requests: reviews waiting for you and your own open PRs with their check status.
/// Uses the GitHub token saved in Settings → Code & AI (needs read access to pull requests).
/// Checks every 5 minutes while switched on, more often only while the module is on screen.
final class CodeHostingService: ObservableObject {
    struct PullRequest: Identifiable, Equatable {
        let id: Int
        let title: String
        let repo: String
        let number: Int
        let url: URL
        var checks: String?      // "success", "failure", "pending"
    }

    @Published private(set) var reviewRequests: [PullRequest] = []
    @Published private(set) var myPullRequests: [PullRequest] = []
    @Published private(set) var status = ""

    /// (title) when a new review request arrives.
    var onNewReview: ((String) -> Void)?

    private var timer: Timer?
    private var knownReviews: Set<Int>?
    private var mode: (active: Bool, visible: Bool)?

    func setActive(_ active: Bool, visible: Bool) {
        if let mode, mode.active == active, mode.visible == visible { return }
        mode = (active, visible)
        timer?.invalidate()
        timer = nil
        guard active else { return }
        refresh()
        let t = Timer(timeInterval: visible ? 90 : 300, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        guard Keychain.token != nil else {
            status = "Add a GitHub token in Settings → Code & Jobs."
            return
        }
        search("is:open is:pr review-requested:@me archived:false") { [weak self] prs in
            guard let self else { return }
            let ids = Set(prs.map(\.id))
            if let known = self.knownReviews {
                for pr in prs where !known.contains(pr.id) { self.onNewReview?(pr.title) }
            }
            self.knownReviews = ids
            self.reviewRequests = prs
        }
        search("is:open is:pr author:@me archived:false") { [weak self] prs in
            guard let self else { return }
            let known = Dictionary(self.myPullRequests.map { ($0.id, $0.checks) }, uniquingKeysWith: { a, _ in a })
            self.myPullRequests = prs.map { pr in var pr = pr; pr.checks = known[pr.id] ?? nil; return pr }
            for pr in prs.prefix(5) { self.loadChecks(for: pr) }
        }
    }

    private func request(_ path: String) -> URLRequest? {
        guard let url = URL(string: "https://api.github.com/\(path)"), let token = Keychain.token else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func search(_ query: String, completion: @escaping ([PullRequest]) -> Void) {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let request = request("search/issues?q=\(encoded)&per_page=10&sort=updated") else { return }
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200, let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let items = json["items"] as? [[String: Any]] else {
                DispatchQueue.main.async {
                    self?.status = code == 401 || code == 403
                        ? "GitHub refused the token. It needs read access to pull requests."
                        : "Couldn't reach GitHub."
                }
                return
            }
            let prs: [PullRequest] = items.compactMap { item in
                guard let id = item["id"] as? Int, let title = item["title"] as? String,
                      let number = item["number"] as? Int,
                      let html = (item["html_url"] as? String).flatMap(URL.init(string:)),
                      let repoURL = item["repository_url"] as? String else { return nil }
                let repo = repoURL.components(separatedBy: "/repos/").last ?? repoURL
                return PullRequest(id: id, title: title, repo: repo, number: number, url: html)
            }
            DispatchQueue.main.async {
                self?.status = ""
                completion(prs)
            }
        }.resume()
    }

    private func loadChecks(for pr: PullRequest) {
        guard let request = request("repos/\(pr.repo)/pulls/\(pr.number)") else { return }
        URLSession.shared.dataTask(with: request) { [weak self] data, _, _ in
            guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let sha = (json["head"] as? [String: Any])?["sha"] as? String,
                  let statusRequest = self?.request("repos/\(pr.repo)/commits/\(sha)/check-runs?per_page=50") else { return }
            URLSession.shared.dataTask(with: statusRequest) { data, _, _ in
                guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let runs = json["check_runs"] as? [[String: Any]] else { return }
                var state = runs.isEmpty ? "none" : "success"
                for run in runs {
                    if (run["status"] as? String) != "completed" { state = state == "failure" ? "failure" : "pending" }
                    let conclusion = run["conclusion"] as? String
                    if conclusion == "failure" || conclusion == "timed_out" || conclusion == "cancelled" { state = "failure" }
                }
                DispatchQueue.main.async {
                    guard let self, let index = self.myPullRequests.firstIndex(where: { $0.id == pr.id }) else { return }
                    self.myPullRequests[index].checks = state
                }
            }.resume()
        }.resume()
    }
}
