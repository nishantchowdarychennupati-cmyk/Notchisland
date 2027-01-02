import Foundation

/// New passwords: letters and signs, or words you can remember.
struct PasswordRecipe: Codable, Equatable {
    var words = false
    var length = 20
    var wordCount = 5
    var digits = true
    var signs = true

    /// Letters that are easily mixed up (l, I, 1, O, 0) are left out.
    private static let small = Array("abcdefghijkmnopqrstuvwxyz"), big = Array("ABCDEFGHJKLMNPQRSTUVWXYZ"), numbers = Array("23456789"), marks = Array("!@#$%&*-_=+?")

    func make(using random: inout some RandomNumberGenerator) -> String {
        if words {
            var list = (0..<min(max(wordCount, 3), 10)).map { _ in Self.list.randomElement(using: &random)! }
            if digits { list[Int.random(in: 0..<list.count, using: &random)] += String(Int.random(in: 2...99, using: &random)) }
            return list.joined(separator: "-")
        }
        var kinds = [Self.small, Self.big]
        if digits { kinds.append(Self.numbers) }
        if signs { kinds.append(Self.marks) }
        let all = kinds.flatMap { $0 }, count = min(max(length, 8), 64)
        // At least one of each kind, since websites insist.
        var letters = kinds.map { $0.randomElement(using: &random)! }
        while letters.count < count { letters.append(all.randomElement(using: &random)!) }
        letters.shuffle(using: &random)
        return String(letters)
    }

    func make() -> String { var random = SystemRandomNumberGenerator(); return make(using: &random) }

    /// How many bits a guesser would have to try.
    var strength: Double {
        if words { return Double(min(max(wordCount, 3), 10)) * log2(Double(Self.list.count)) }
        let all = Self.small.count + Self.big.count + (digits ? Self.numbers.count : 0) + (signs ? Self.marks.count : 0)
        return Double(min(max(length, 8), 64)) * log2(Double(all))
    }

    var verdict: String { strength < 50 ? "Fair" : strength < 75 ? "Strong" : "Very strong" }

    /// Short, everyday and hard to mistake for one another.
    static let list: [String] = {
        let text = """
        acorn actor adapt admit adult agent agree ahead alarm album alert alive alley alloy almond amber amuse anchor angle ankle apple apron arch arena argue arrow artist aspen atlas attic audio autumn avenue awake award bacon badge bagel baker balcony bamboo banana banjo barrel basil basket beach beacon beard beaver bench berry bike birch bishop bison blanket blaze blend blink bloom blossom blue board boat bonus book border bottle boulder bowl bracket branch brass bread breeze brick bridge bright brisk broad bronze brook broom brother brush bubble bucket buckle budget buffalo bugle builder bundle bunny burger butter button cabin cable cactus camel camera camp canal candle canoe canvas canyon captain caramel cargo carpet carrot castle cattle cedar cello cement chalk chapter charm cheese cherry chess chest chief chimney choir cinema circle citrus clay clever cliff clock cloud clover coach coast cobalt cocoa coconut coffee comet compass concert copper coral corner cotton couch cousin cover coyote cradle crane crater crayon creek cricket crisp crown crystal cube cupcake curtain curve cushion cycle daisy dancer dawn deer delta denim depth desert desk diamond diary dinner dipper disco dolphin domino donkey door dragon drama drawer dream drift drum duck dune eagle early earth easel echo eclipse editor elbow elder elephant elm ember emerald engine envelope evening exact explorer fabric falcon family farmer feather fence fern ferry fiddle field fiesta filter finch finger firefly fjord flag flame flannel flask fleet flint flock floor flour flower flute foam focus forest fork fossil fountain fox frame freckle fresh friend frost fruit galaxy gallery garden garlic gate gazelle gecko gentle geyser giant ginger giraffe glacier glass globe glove goat golden goose gorilla grain granite grape gravel green grid grill grove guitar gull hammer hammock harbor harvest hawk hazel heart hedge helmet herald heron hill hobby holiday honey hood hopper horizon horse hotel house humble hunter husky igloo index indigo ink iris iron island ivory ivy jacket jaguar jasmine jelly jewel jigsaw jolly journal jungle juniper kayak kettle kitchen kite kiwi koala label ladder lagoon lake lamp lantern laptop lark laser laurel lava lemon lentil letter lettuce level library lilac lily lime linen lion lizard lobster locket lodge lotus lucky lunar lunch magic magnet mango maple marble market marlin mascot meadow medal melody melon mentor mercury metal meteor middle mill mineral mint mirror mitten mocha modern monkey moose morning mosaic moss motor mountain muffin mural museum mushroom music mustard napkin narrow nature navy nebula nectar needle nest nickel noble noodle north notebook novel nugget nutmeg oak oasis oatmeal ocean octopus olive onion opal opera orange orbit orchard orchid organ otter oven owl oyster paddle paint palace palm pancake panda panel panther paper parade parrot pasta patio peach peacock peanut pearl pebble pecan pelican pencil penguin pepper piano picnic pigeon pillow pilot pine pirate pistachio planet plaza plum pocket poem polar pond pony poplar poppy porch potato prairie prism pudding puffin pumpkin puppet puzzle pyramid quartz queen quiet quill quilt rabbit raccoon radar radio raft rainbow ranch raven ravine reef ribbon ridge river robin robot rocket roof rooster rose ruby rudder rustic saddle saffron sage sailor salmon sandal sapphire satin saturn sauce scarf school science scooter scout season secret shadow shark sheep shelf shell shield ship shore shovel signal silk silver singer sister skate sketch sky sleigh slope smile smooth snail snow soccer sofa solar sonnet soup south spark sparrow spice spider spiral spoon spring spruce square squash squid squirrel stable stadium stage stamp star statue steam stone stork storm story stove straw stream street studio sugar summer summit sun sunset surf swan sweater swift table tango teacher teapot temple tennis theater thimble thistle thunder ticket tiger timber toast toffee tomato topaz torch tower town tractor trail train travel treasure tree triangle trophy trumpet tulip tundra tunnel turkey turtle tuxedo twig umbrella uncle union urban valley vanilla velvet vessel village vine violet violin visitor vivid volcano voyage waffle wagon walnut walrus water wave weaver whale wheat whistle willow window winter wizard wolf wombat wonder wooden wool world yacht yarn yellow yogurt zebra zephyr zinnia zipper
        """
        return Array(Set(text.split(whereSeparator: \.isWhitespace).map(String.init))).sorted()
    }()
}
