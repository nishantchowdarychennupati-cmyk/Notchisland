import Foundation

/// The code tables and filter of the MP3 standard (ISO 11172-3), taken from PDMP3 by Krister Lagerström and others, which is in the
/// public domain. In the code tables a letter says how many bits a code has (a = 1) and what follows is the code itself.
enum MP3Tables {
    static let window: [Float] = """
    0 -1 -1 -1 -1 -1 -1 -2 -2 -2 -2 -3 -3 -4 -4 -5 -5 -6 -7 -7 -8 -9 -10 -11 -13 -14 -16 -17 -19 -21 -24 -26 -29 -31 -35 -38 -41 -45 -49 -53 -58 -63 -68
    -73 -79 -85 -91 -97 -104 -111 -117 -125 -132 -139 -147 -154 -161 -169 -176 -183 -190 -196 -202 -208 213 218 222 225 227 228 228 227 224 221 215 208
    200 189 177 163 146 127 106 83 57 29 -2 -36 -72 -111 -153 -197 -244 -294 -347 -401 -459 -519 -581 -645 -711 -779 -848 -919 -991 -1064 -1137 -1210
    -1283 -1356 -1428 -1498 -1567 -1634 -1698 -1759 -1817 -1870 -1919 -1962 -2001 -2032 -2057 -2075 -2085 -2087 -2080 -2063 2037 2000 1952 1893 1822 1739
    1644 1535 1414 1280 1131 970 794 605 402 185 -45 -288 -545 -814 -1095 -1388 -1692 -2006 -2330 -2663 -3004 -3351 -3705 -4063 -4425 -4788 -5153 -5517
    -5879 -6237 -6589 -6935 -7271 -7597 -7910 -8209 -8491 -8755 -8998 -9219 -9416 -9585 -9727 -9838 -9916 -9959 -9966 -9935 -9863 -9750 -9592 -9389 -9139
    -8840 -8492 -8092 -7640 -7134 6574 5959 5288 4561 3776 2935 2037 1082 70 -998 -2122 -3300 -4533 -5818 -7154 -8540 -9975 -11455 -12980 -14548 -16155
    -17799 -19478 -21189 -22929 -24694 -26482 -28289 -30112 -31947 -33791 -35640 -37489 -39336 -41176 -43006 -44821 -46617 -48390 -50137 -51853 -53534
    -55178 -56778 -58333 -59838 -61289 -62684 -64019 -65290 -66494 -67629 -68692 -69679 -70590 -71420 -72169 -72835 -73415 -73908 -74313 -74630 -74856
    -74992 75038 74992 74856 74630 74313 73908 73415 72835 72169 71420 70590 69679 68692 67629 66494 65290 64019 62684 61289 59838 58333 56778 55178 53534
    51853 50137 48390 46617 44821 43006 41176 39336 37489 35640 33791 31947 30112 28289 26482 24694 22929 21189 19478 17799 16155 14548 12980 11455 9975
    8540 7154 5818 4533 3300 2122 998 -70 -1082 -2037 -2935 -3776 -4561 -5288 -5959 6574 7134 7640 8092 8492 8840 9139 9389 9592 9750 9863 9935 9966 9959
    9916 9838 9727 9585 9416 9219 8998 8755 8491 8209 7910 7597 7271 6935 6589 6237 5879 5517 5153 4788 4425 4063 3705 3351 3004 2663 2330 2006 1692 1388
    1095 814 545 288 45 -185 -402 -605 -794 -970 -1131 -1280 -1414 -1535 -1644 -1739 -1822 -1893 -1952 -2000 2037 2063 2080 2087 2085 2075 2057 2032 2001
    1962 1919 1870 1817 1759 1698 1634 1567 1498 1428 1356 1283 1210 1137 1064 991 919 848 779 711 645 581 519 459 401 347 294 244 197 153 111 72 36 2 -29
    -57 -83 -106 -127 -146 -163 -177 -189 -200 -208 -215 -221 -224 -227 -228 -228 -227 -225 -222 -218 213 208 202 196 190 183 176 169 161 154 147 139 132
    125 117 111 104 97 91 85 79 73 68 63 58 53 49 45 41 38 35 31 29 26 24 21 19 17 16 14 13 11 10 9 8 7 7 6 5 5 4 4 3 3 2 2 2 2 1 1 1 1 1 1
    """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map { Float($0)! / 65536 / 32 }

    /// Every table: how many values each of a pair can have, the length of every code and the code.
    struct Codes { let width: Int, lengths: [UInt8], codes: [UInt32] }

    static let codes: [Int: Codes] = [
        1: read(2, """
        a1 c1 b1 c0
        """),
        2: read(3, """
        a1 c2 f1 c3 c1 e1 e3 e2 f0
        """),
        3: read(3, """
        b3 b2 f1 c1 b1 e1 e3 e2 f0
        """),
        5: read(4, """
        a1 c2 f6 g5 c3 c1 f4 g4 f7 f5 g7 h1 g6 f1 g1 h0
        """),
        6: read(4, """
        c7 c3 e5 g1 c6 b2 d3 e2 d5 d4 e4 f1 f3 e3 f2 g0
        """),
        7: read(6, """
        a1 c2 fa h13 h10 ia c3 d3 f7 ga g5 h3 fb e4 gd h11 h8 i4 gc gb h12 if ib i2 g7 g6 h9 ie i3 j1 h6 h4 i5 j3 j2 j0
        """),
        8: read(6, """
        b3 c4 f6 h12 hc i5 c5 b1 d2 h10 h9 h3 f7 d3 f5 he h7 i3 h13 h11 hf id ia j4 hd g5 h8 ib j5 j1 ic h4 i4 i1 k1 k0
        """),
        9: read(6, """
        c7 c5 e9 fe hf i7 c6 c4 d5 e5 f6 h7 d7 d6 e8 f8 g8 h5 ff e6 f9 ga g5 h1 gb f7 g9 g6 h4 i1 he g4 h6 h2 i6 i0
        """),
        10: read(8, """
        a1 c2 fa h17 i23 i1e ic j11 c3 d3 f8 gc h12 i15 hc h7 fb f9 gf h15 i20 j28 i13 i6 ge gd h16 i22 j2e j17 i12 j7 h14 h13 i21 j2f j1b j16 j9 j3 i1f i16
        j29 j1a k15 k14 j5 k3 he hd ia jb j10 j6 k5 k1 i9 h8 i7 j8 j4 k4 k2 k0
        """),
        11: read(8, """
        b3 c4 ea g18 h22 i21 h15 if c5 c3 d4 fa h20 h11 gb ha eb e7 fd g12 h1e i1f h14 h5 g19 fb g13 i3b h1b j12 hc i5 h23 h21 h1f i3a i1e j10 i7 j5 h1c h1a
        i20 j13 j11 kf j8 ke he gc g9 hd ie j9 j4 j1 hb g4 h6 i6 j6 j3 j2 j0
        """),
        12: read(8, """
        d9 c6 e10 g21 h29 i27 i26 i1a c7 c5 d6 e9 g17 g10 h1a hb e11 d7 eb fe g15 h1e ga h7 f11 ea ff fc g12 h1c he h5 g20 fd g16 g13 h12 h10 h9 i5 h28 g11
        h1f h1d h11 id h4 i2 h1b gc gb hf ha i7 i4 j1 i1b hc h8 ic i6 i3 i1 j0
        """),
        13: read(16, """
        a1 d5 fe g15 h22 i33 i2e j47 i2a j34 k44 k34 l43 l2c m2b m13 c3 d4 fc g13 h1f h1a i2c i21 i1f i18 j20 j18 k1f l23 l16 le ff fd g17 h24 i3b i31 j4d j41
        i1d j28 j1e k28 k1b l21 m2a m10 g16 g14 h25 i3d i38 j4f j49 j40 j2b k4c k38 k25 k1a l1f m19 me h23 g10 i3c i39 j61 j4b k72 k5b j36 k49 k37 l29 l30 m35
        m17 n18 i3a h1b i32 j60 j4c j46 k5d k54 k4d k3a l4f k1d m4a m31 n29 n11 i2f i2d j4e j4a k73 k5e k5a k4f k45 l53 l47 l32 m3b m26 n24 nf j48 i22 j38 k5f
        k5c k55 l5b l5a l56 l49 m4d m41 m33 n2c p2b p2a i2b h14 i1e j2c j37 k4e k48 l57 l4e l3d l2e m36 m25 n1e o14 o10 j35 i19 j29 j25 k2c k3b k36 m51 l42
        m4c m39 n36 n25 n12 p27 ob j23 j21 j1f k39 k2a l52 l48 m50 l2f m3a n37 m15 n16 o1a p26 q16 k35 j19 j17 k26 l46 l3c l33 l24 m37 m1a m22 n17 o1b oe o9
        p7 k22 k20 k1c l27 l31 m4b l1e m34 n30 n28 o34 o1c o12 p11 p9 p5 l2d k15 l22 m40 m38 m32 n31 n2d n1f n13 nc of pa o7 p6 p3 m30 l17 l14 m27 m24 m23 o35
        n15 n10 q17 od oa o6 q1 p4 p2 l10 lf m11 n1b n19 n14 o1d nb o11 oc p10 p8 s1 r1 s0 p1
        """),
        15: read(16, """
        c7 dc e12 g35 g2f h4c i7c i6c i59 j7b j6c k77 k6b k51 l7a m3f dd c5 e10 f1b g2e g24 h3d h33 h2a i46 i34 j53 j41 j29 k3b k24 e13 e11 ef f18 g29 g22 h3b
        h30 h28 i40 i32 j4e j3e k50 k38 k21 f1d f1c f19 g2b g27 h3f h37 i5d i4c i3b j5d j48 j36 k4b k32 k1d g34 f16 g2a g28 h43 h39 i5f i4f i48 i39 j59 j45
        j31 k42 k2e k1b h4d g25 g23 h42 h3a h34 i5b i4a i3e i30 j4f j3f k5a k3e k28 l26 i7d g20 h3c h38 h32 i5c i4e i41 i37 j57 j47 j33 k49 k33 l46 l1e i6d
        h35 h31 i5e i58 i4b i42 j7a j5b j49 j38 j2a k40 k2c k15 l19 i5a h2b h29 i4d i49 i3f i38 j5c j4d j42 j2f k43 k30 l35 l24 l14 i47 h22 i43 i3c i3a i31
        j58 j4c j43 k6a k47 k36 k26 l27 l17 lf j6d i35 i33 i2f j5a j52 j3a j39 j30 k48 k39 k29 k17 l1b m3e l9 j56 i2a i28 i25 j46 j40 j34 j2b k46 k37 k2a k19
        l1d l12 lb mb k76 j44 i1e j37 j32 j2e k4a k41 k31 k27 k18 k10 l16 ld me m7 k5b j2c j27 j26 j22 k3f k34 k2d k1f l34 l1c l13 le l8 m9 m3 l7b k3c k3a k35
        k2f k2b k20 k16 l25 l18 l11 lc mf ma l2 m1 l47 k25 k22 k1e k1c k14 k11 l1a l15 l10 la l6 m8 m6 m2 m0
        """),
        16: read(16, """
        a1 d5 fe h2c i4a i3f j6e j5d kac k95 k8a lf2 le1 lc3 m178 i11 c3 d4 fc g14 h23 i3e i35 i2f j53 j4b j44 k77 lc9 k6b lcf h9 ff fd g17 h26 i43 i3a j67
        j5a ka1 j48 k7f k75 k6e ld1 lce i10 h2d g15 h27 i45 i40 j72 j63 j57 k9e k8c lfc ld4 lc7 m183 m16d j1a i4b h24 i44 i41 j73 j65 kb3 ka4 k9b l108 lf6 le2
        m18b m17e m16a i9 i42 h1e i3b i38 j66 kb9 kad l109 k8e lfd le8 m190 m184 m17a n1bd j10 j6f i36 i34 j64 kb8 kb2 ka0 k85 l101 lf4 le4 ld9 m181 m16e n2cb
        ja j62 i30 j5b j58 ka5 k9d k94 l105 lf8 m197 m18d m174 m17c o379 o374 j8 j55 j54 j51 k9f k9c k8f l104 lf9 m1ab m191 m188 m17f n2d7 n2c9 n2c4 j7 k9a
        j4c j49 k8d k83 l100 lf5 m1aa m196 m18a m180 n2df m167 n2c6 m160 kb k8b k81 j43 k7d lf7 le9 le5 ldb m189 n2e7 n2e1 n2d0 o375 o372 n1b7 j4 lf3 k78 k76
        k73 le3 ldf m18c n2ea n2e6 n2e0 n2d1 n2c8 n2c2 mdf n1b4 k6 lca le0 lde lda ld8 m185 m182 m17d m16c o378 n1bb n2c3 n1b8 n1b5 p6c0 k4 n2eb ld3 ld2 ld0
        m172 m17b n2de n2d3 n2ca p6c7 o373 o36d o36c qd83 o361 k2 m179 m171 k66 lbb n2d6 n2d2 m166 n2c7 n2c5 o362 p6c6 o367 qd82 o366 n1b2 k0 ic ha h7 ib ia
        j11 jb j9 kd kc ka k7 k5 k3 k1 h3
        """),
        24: read(16, """
        df dd f2e g50 h92 i106 if8 j1b2 j1aa k29d k28d k289 k26d k205 l408 i58 de dc e15 f26 g47 h82 h7a id8 id1 ic6 j147 j159 j13f j129 j117 h2a f2f e16 f29
        g4a g44 h80 h78 idd icf ic2 ib6 j154 j13b j127 k21d g12 g51 f27 g4b g46 h86 h7d h74 idc icc ibe ib2 j145 j137 j125 j10f g10 h93 g48 g45 h87 h7f h76
        h70 id2 ic8 ibc j160 j143 j132 j11d k21c ge i107 g42 h81 h7e h77 h72 id6 ica ic0 ib4 j155 j13d j12d j119 j106 gc if9 h7b h79 h75 h71 id7 ice ic3 ib9
        j15b j14a j134 j123 j110 k208 ga j1b3 h73 h6f h6d id3 icb ic4 ibb j161 j14c j139 j12a j11b k213 k17d h11 j1ab id4 id0 icd ic9 ic1 iba ib1 ia9 j140
        j12f j11e j10c k202 k179 h10 j14f ic7 ic5 ibf ibd ib5 iae j14d j141 j131 j121 j113 k209 k17b k173 hb k29c ib8 ib7 ib3 iaf j158 j14b j13a j130 j122
        j115 k212 k17f k175 k16e ha k28c j15a iab ia8 ia4 j13e j135 j12b j11f j114 j107 k201 k177 k170 k16a h6 k288 j142 j13c j138 j133 j12e j124 j11c j10d
        j105 k200 k178 k172 k16c k167 h4 k26c j12c j128 j126 j120 j11a j111 j10a k203 k17c k176 k171 k16d k169 k165 h2 l409 j118 j116 j112 j10b j108 j103 k17e
        k17a k174 k16f k16b k168 k166 k164 h0 h2b g14 g13 g11 gf gd gb g9 g7 g6 g4 h7 h5 h3 h1 d3
        """),
        32: read(16, """
        a1 d5 d4 e5 d6 f5 e4 f4 d7 e3 e6 f0 e7 f2 f3 f1
        """)
    ]

    private static func read(_ width: Int, _ text: String) -> Codes {
        let all = text.split(whereSeparator: { $0 == " " || $0 == "\n" })
        return Codes(width: width, lengths: all.map { $0.utf8.first! - 96 }, codes: all.map { UInt32($0.dropFirst(), radix: 16)! })
    }
}
