import Foundation

/// A PowerPoint file with a picture on every slide.
enum SlidesWriter {
    struct Picture { var data: Data; var ending: String; var width: Int; var height: Int }

    /// Slides are as wide as the first picture is, or 16:9 for a mix.
    static func write(_ pictures: [Picture], title: String) -> Data {
        let shapes = Set(pictures.map { (Double($0.width) / Double(max($0.height, 1)) * 20).rounded() })
        let ratio = shapes.count == 1 && (0.5...2.4).contains(Double(pictures[0].width) / Double(max(pictures[0].height, 1))) ? Double(pictures[0].width) / Double(pictures[0].height) : 16.0 / 9
        let width = ratio >= 1 ? 12_192_000 : Int(9_144_000 * ratio), height = Int(Double(width) / ratio)
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n", office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", package = "http://schemas.openxmlformats.org/package/2006"
        let names = "xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"\(office)\" xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\"", type = "application/vnd.openxmlformats-officedocument.presentationml"
        func file(_ name: String, _ words: String) -> MiniZip.Entry { MiniZip.Entry(name: name, data: Data((head + words).utf8)) }
        func relations(_ list: [(String, String)]) -> String { "<Relationships xmlns=\"\(package)/relationships\">" + list.enumerated().map { "<Relationship Id=\"rId\($0 + 1)\" Type=\"\(office)/\($1.0)\" Target=\"\($1.1)\"/>" }.joined() + "</Relationships>" }
        let empty = "<p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"0\" cy=\"0\"/><a:chOff x=\"0\" y=\"0\"/><a:chExt cx=\"0\" cy=\"0\"/></a:xfrm></p:grpSpPr>"
        let endings = Set(pictures.map(\.ending))
        var types = "<Types xmlns=\"\(package)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        for ending in endings.sorted() { types += "<Default Extension=\"\(ending)\" ContentType=\"image/\(ending == "jpg" ? "jpeg" : ending)\"/>" }
        types += "<Override PartName=\"/ppt/presentation.xml\" ContentType=\"\(type).presentation.main+xml\"/><Override PartName=\"/ppt/slideMasters/slideMaster1.xml\" ContentType=\"\(type).slideMaster+xml\"/><Override PartName=\"/ppt/slideLayouts/slideLayout1.xml\" ContentType=\"\(type).slideLayout+xml\"/><Override PartName=\"/ppt/theme/theme1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.theme+xml\"/><Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/>"
        for i in pictures.indices { types += "<Override PartName=\"/ppt/slides/slide\(i + 1).xml\" ContentType=\"\(type).slide+xml\"/>" }
        var entries = [
            file("[Content_Types].xml", types + "</Types>"),
            file("_rels/.rels", "<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"ppt/presentation.xml\"/><Relationship Id=\"rId2\" Type=\"\(package)/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/></Relationships>"),
            file("docProps/core.xml", "<cp:coreProperties xmlns:cp=\"\(package)/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>\(Tree.escaped(title))</dc:title></cp:coreProperties>"),
            file("ppt/presentation.xml", "<p:presentation \(names)><p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"rId1\"/></p:sldMasterIdLst><p:sldIdLst>" + pictures.indices.map { "<p:sldId id=\"\(256 + $0)\" r:id=\"rId\($0 + 3)\"/>" }.joined() + "</p:sldIdLst><p:sldSz cx=\"\(width)\" cy=\"\(height)\"/><p:notesSz cx=\"6858000\" cy=\"9144000\"/></p:presentation>"),
            file("ppt/_rels/presentation.xml.rels", relations([("slideMaster", "slideMasters/slideMaster1.xml"), ("theme", "theme/theme1.xml")] + pictures.indices.map { ("slide", "slides/slide\($0 + 1).xml") })),
            file("ppt/slideMasters/slideMaster1.xml", "<p:sldMaster \(names)><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val=\"FFFFFF\"/></a:solidFill><a:effectLst/></p:bgPr></p:bg><p:spTree>\(empty)</p:spTree></p:cSld><p:clrMap bg1=\"lt1\" tx1=\"dk1\" bg2=\"lt2\" tx2=\"dk2\" accent1=\"accent1\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\" accent5=\"accent5\" accent6=\"accent6\" hlink=\"hlink\" folHlink=\"folHlink\"/><p:sldLayoutIdLst><p:sldLayoutId id=\"2147483649\" r:id=\"rId1\"/></p:sldLayoutIdLst><p:txStyles><p:titleStyle/><p:bodyStyle/><p:otherStyle/></p:txStyles></p:sldMaster>"),
            file("ppt/slideMasters/_rels/slideMaster1.xml.rels", relations([("slideLayout", "../slideLayouts/slideLayout1.xml"), ("theme", "../theme/theme1.xml")])),
            file("ppt/slideLayouts/slideLayout1.xml", "<p:sldLayout \(names) type=\"blank\" preserve=\"1\"><p:cSld name=\"Blank\"><p:spTree>\(empty)</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>"),
            file("ppt/slideLayouts/_rels/slideLayout1.xml.rels", relations([("slideMaster", "../slideMasters/slideMaster1.xml")])),
            file("ppt/theme/theme1.xml", theme)
        ]
        for (i, picture) in pictures.enumerated() {
            // As big as fits, in the middle.
            let scale = min(Double(width) / Double(picture.width), Double(height) / Double(picture.height)), w = Int(Double(picture.width) * scale), h = Int(Double(picture.height) * scale)
            entries.append(file("ppt/slides/slide\(i + 1).xml", "<p:sld \(names)><p:cSld><p:spTree>\(empty)<p:pic><p:nvPicPr><p:cNvPr id=\"2\" name=\"Picture \(i + 1)\"/><p:cNvPicPr><a:picLocks noChangeAspect=\"1\"/></p:cNvPicPr><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed=\"rId2\"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm><a:off x=\"\((width - w) / 2)\" y=\"\((height - h) / 2)\"/><a:ext cx=\"\(w)\" cy=\"\(h)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></p:spPr></p:pic></p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>"))
            entries.append(file("ppt/slides/_rels/slide\(i + 1).xml.rels", relations([("slideLayout", "../slideLayouts/slideLayout1.xml"), ("image", "../media/image\(i + 1).\(picture.ending)")])))
            entries.append(MiniZip.Entry(name: "ppt/media/image\(i + 1).\(picture.ending)", data: picture.data, isStored: true))
        }
        return MiniZip.write(entries)
    }

    private static let theme: String = {
        let fill = "<a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill>", colours = [("dk2", "44546A"), ("lt2", "E7E6E6"), ("accent1", "4472C4"), ("accent2", "ED7D31"), ("accent3", "A5A5A5"), ("accent4", "FFC000"), ("accent5", "5B9BD5"), ("accent6", "70AD47"), ("hlink", "0563C1"), ("folHlink", "954F72")]
        let font = "<a:latin typeface=\"Calibri\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/>", line = "<a:ln w=\"9525\">\(fill)</a:ln>", effect = "<a:effectStyle><a:effectLst/></a:effectStyle>"
        return "<a:theme xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" name=\"Plain\"><a:themeElements><a:clrScheme name=\"Plain\"><a:dk1><a:sysClr val=\"windowText\" lastClr=\"000000\"/></a:dk1><a:lt1><a:sysClr val=\"window\" lastClr=\"FFFFFF\"/></a:lt1>"
            + colours.map { "<a:\($0.0)><a:srgbClr val=\"\($0.1)\"/></a:\($0.0)>" }.joined()
            + "</a:clrScheme><a:fontScheme name=\"Plain\"><a:majorFont>\(font)</a:majorFont><a:minorFont>\(font)</a:minorFont></a:fontScheme><a:fmtScheme name=\"Plain\"><a:fillStyleLst>\(fill)\(fill)\(fill)</a:fillStyleLst><a:lnStyleLst>\(line)\(line)\(line)</a:lnStyleLst><a:effectStyleLst>\(effect)\(effect)\(effect)</a:effectStyleLst><a:bgFillStyleLst>\(fill)\(fill)\(fill)</a:bgFillStyleLst></a:fmtScheme></a:themeElements></a:theme>"
    }()
}
