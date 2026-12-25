import BurnishKit
import Foundation

/// What people call the systems of an ES-DE library, by folder name. Names of products, the same in every language.
enum SystemNames {
    static func name(for folder: String) -> String { names[folder.lowercased()] ?? folder }

    private static let names: [String: String] = [
        "3do": "3DO", "adam": "Coleco Adam", "advision": "Adventure Vision", "amiga": "Amiga", "amigacd32": "Amiga CD32",
        "amstradcpc": "Amstrad CPC", "apfm1000": "APF-M1000", "apple2": "Apple II", "apple2gs": "Apple IIGS", "aquarius": "Mattel Aquarius",
        "arcade": "Arcade", "arcadia": "Arcadia 2001", "archimedes": "Acorn Archimedes", "arduboy": "Arduboy", "astrocde": "Bally Astrocade",
        "atari2600": "Atari 2600", "atari5200": "Atari 5200", "atari7800": "Atari 7800", "atari800": "Atari 800", "atarijaguar": "Atari Jaguar",
        "atarijaguarcd": "Atari Jaguar CD", "atarilynx": "Atari Lynx", "atarist": "Atari ST", "atom": "Acorn Atom", "atomiswave": "Atomiswave",
        "bbcmicro": "BBC Micro", "c128": "Commodore 128", "c64": "Commodore 64", "casloopy": "Casio Loopy", "cassettevision": "Cassette Vision",
        "cdimono1": "CD-i", "cdtv": "Commodore CDTV", "channelf": "Channel F", "chihiro": "Sega Chihiro", "coco": "TRS-80 CoCo",
        "colecovision": "ColecoVision", "commanderx16": "Commander X16", "cps1": "CPS-1", "cps2": "CPS-2", "cps3": "CPS-3", "crvision": "CreatiVision",
        "daphne": "Daphne", "doom": "Doom", "doom3": "Doom 3", "dos": "DOS", "dragon32": "Dragon 32", "dreamcast": "Dreamcast", "dsiware": "DSiWare",
        "easyrpg": "EasyRPG", "electron": "Acorn Electron", "enterprise": "Enterprise", "fbneo": "FinalBurn Neo", "fds": "Famicom Disk System",
        "flash": "Flash", "fm7": "FM-7", "fmtowns": "FM Towns", "gamate": "Gamate", "gameandwatch": "Game & Watch", "gamecom": "Game.com",
        "gamegear": "Game Gear", "gb": "Game Boy", "gba": "Game Boy Advance", "gbc": "Game Boy Color", "gc": "GameCube", "gamecube": "GameCube",
        "genesis": "Genesis", "gp32": "GP32", "gx4000": "Amstrad GX4000", "hikaru": "Sega Hikaru", "intellivision": "Intellivision", "j2me": "Java ME",
        "laseractive": "LaserActive", "lcdgames": "LCD Games", "lutro": "Lutro", "macintosh": "Macintosh", "mame": "MAME", "mastersystem": "Master System",
        "megacd": "Mega-CD", "megadrive": "Mega Drive", "megaduck": "Mega Duck", "model1": "Sega Model 1", "model2": "Sega Model 2",
        "model3": "Sega Model 3", "msx": "MSX", "msx1": "MSX", "msx2": "MSX2", "n3ds": "Nintendo 3DS", "n64": "Nintendo 64", "n64dd": "Nintendo 64DD",
        "namco22": "Namco System 22", "naomi": "NAOMI", "naomi2": "NAOMI 2", "naomigd": "NAOMI GD-ROM", "nds": "Nintendo DS", "neogeo": "Neo Geo",
        "neogeocd": "Neo Geo CD", "nes": "NES", "famicom": "Famicom", "ngage": "N-Gage", "ngp": "Neo Geo Pocket", "ngpc": "Neo Geo Pocket Color",
        "odyssey2": "Odyssey²", "oric": "Oric", "pc88": "PC-88", "pc98": "PC-98", "pcengine": "PC Engine", "pcenginecd": "PC Engine CD", "pcfx": "PC-FX",
        "pet": "Commodore PET", "pico8": "PICO-8", "playdia": "Playdia", "plus4": "Commodore Plus/4", "pokemini": "Pokémon Mini", "ports": "Ports",
        "ps2": "PlayStation 2", "ps3": "PlayStation 3", "ps4": "PlayStation 4", "psp": "PSP", "pspminis": "PSP Minis", "psvita": "PS Vita",
        "psx": "PlayStation", "pv1000": "Casio PV-1000", "quake": "Quake", "samcoupe": "SAM Coupé", "satellaview": "Satellaview", "saturn": "Saturn",
        "scummvm": "ScummVM", "scv": "Super Cassette Vision", "sega32x": "Sega 32X", "segacd": "Sega CD", "segapico": "Sega Pico",
        "sfc": "Super Famicom", "sg-1000": "SG-1000", "sgb": "Super Game Boy", "snes": "SNES", "snes-msu1": "SNES MSU-1", "socrates": "VTech Socrates",
        "spectravideo": "Spectravideo", "steam": "Steam", "stv": "Sega ST-V", "sufami": "SuFami Turbo", "supergrafx": "SuperGrafx",
        "supervision": "Watara Supervision", "supracan": "Super A'Can", "switch": "Nintendo Switch", "tg16": "TurboGrafx-16", "tg-cd": "TurboGrafx-CD",
        "ti99": "TI-99/4A", "tic80": "TIC-80", "triforce": "Triforce", "turbografxcd": "TurboGrafx-CD", "uzebox": "Uzebox", "vc4000": "VC 4000",
        "vectrex": "Vectrex", "vic20": "VIC-20", "videopac": "Videopac", "virtualboy": "Virtual Boy", "vpinball": "Visual Pinball",
        "vsmile": "V.Smile", "wasm4": "WASM-4", "wii": "Wii", "wiiu": "Wii U", "wiiware": "WiiWare", "wonderswan": "WonderSwan",
        "wonderswancolor": "WonderSwan Color", "x1": "Sharp X1", "x68000": "X68000", "xbla": "Xbox Live Arcade", "xbox": "Xbox", "xbox360": "Xbox 360",
        "zmachine": "Z-machine", "zx81": "ZX81", "zxspectrum": "ZX Spectrum",
    ]
}

enum MediaTypes {
    /// In the order of the Library page: the largest pictures on a game's page first.
    private static let order = ["fanart", "screenshots", "titlescreens", "covers", "2dboxes", "3dboxes", "backcovers", "miximages",
                                "logos", "marquees", "physicalmedia", "bezels", "custom", ESDELayout.systemArt]

    static func sorted(_ types: some Sequence<String>) -> [String] {
        types.sorted { (order.firstIndex(of: $0) ?? order.count, $0) < (order.firstIndex(of: $1) ?? order.count, $1) }
    }

    static func title(for type: String) -> String {
        switch type {
        case "fanart": String(localized: "Fanart", comment: "ES-DE media type")
        case "screenshots": String(localized: "Screenshots", comment: "ES-DE media type")
        case "titlescreens": String(localized: "Title Screens", comment: "ES-DE media type")
        case "covers": String(localized: "Covers", comment: "ES-DE media type")
        case "2dboxes": String(localized: "2D Boxes", comment: "ES-DE media type")
        case "3dboxes": String(localized: "3D Boxes", comment: "ES-DE media type")
        case "backcovers": String(localized: "Back Covers", comment: "ES-DE media type")
        case "miximages": String(localized: "Miximages", comment: "ES-DE media type")
        case "logos": String(localized: "Logos", comment: "ES-DE media type")
        case "marquees": String(localized: "Marquees", comment: "ES-DE media type")
        case "physicalmedia": String(localized: "Discs and Cartridges", comment: "ES-DE media type: physicalmedia")
        case "bezels": String(localized: "Bezels", comment: "ES-DE media type")
        case "custom": String(localized: "Custom", comment: "ES-DE media type")
        case ESDELayout.systemArt: String(localized: "System Art", comment: "Pictures of a console, beside its games' media")
        case LibraryModel.everything: String(localized: "All Pictures", comment: "The only row for a folder that isn't an ES-DE library")
        default: type
        }
    }
}
