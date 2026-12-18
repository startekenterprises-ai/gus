import Foundation

/// Avatar Creator Tier 1 (v0.94.0, Glenn 2026-12-18:
/// "let's try recreating me via our new avatar creator
/// once working" — then "make it so, engage").
///
/// The friction this removes: people already pay
/// $800/mo for avatar makers whose annoying steps are
/// uploading your face to someone's cloud and license
/// strings saying the avatar is THEIR content. This
/// creator runs entirely on this iPhone: pick a preset,
/// adjust, and a .vrm is generated here from fully
/// original StarTek meshes — no cloud, no account, no
/// license strings. Yours to use commercially.
///
/// How it works: a pure-Swift procedural VRM 1.0
/// writer. Parts (head, ears, nose, eyes, brows,
/// mouth, optional stubble/beard, glasses, hair,
/// outfit, arms, hands, legs, shoes) are ellipsoids,
/// cylinders, and boxes generated in code, vertex-
/// colored, single-bone weighted onto a standard
/// humanoid rig in T-pose (the stage lowers the arms,
/// same as every model it hosts). Head morph targets
/// carry the expressions the stage drives: aa/ih/ou/
/// ee/oh for speech, blink, happy.
///
/// Honest limits: this is a clean stylized character,
/// not a photoreal scan — Tier 1 is presets and
/// sliders. Selfie-to-avatar is a later tier. The Mac
/// creator is a follow-up; the .vrm made here exports
/// and imports anywhere VRM does.

struct AvatarSwatch: Equatable, Identifiable {
    let name: String
    let r: Double
    let g: Double
    let b: Double
    var id: String { name }
}

enum AvatarHairStyle: String, CaseIterable, Identifiable {
    case bald = "Bald"
    case short = "Short"
    case long = "Long"
    var id: String { rawValue }
}

enum AvatarFacialHair: String, CaseIterable, Identifiable {
    case none = "None"
    case stubble = "Stubble"
    case beard = "Beard"
    var id: String { rawValue }
}

enum AvatarOutfit: String, CaseIterable, Identifiable {
    case suit = "Suit"
    case casual = "Casual"
    var id: String { rawValue }
}

struct AvatarCreatorOptions: Equatable {
    var presetName: String
    var skinIndex: Int
    var hairStyle: AvatarHairStyle
    var hairColorIndex: Int
    var glasses: Bool
    var facialHair: AvatarFacialHair
    var outfit: AvatarOutfit
    var outfitColorIndex: Int
    var shoeColorIndex: Int
    /// 0.8 slim … 1.0 regular … 1.25 broad.
    var build: Double
    /// 0.92 … 1.08 of the ~1.78 m base figure.
    var height: Double
}

enum AvatarCreatorPalette {
    static let skins: [AvatarSwatch] = [
        AvatarSwatch(name: "Fair", r: 0.96, g: 0.80, b: 0.68),
        AvatarSwatch(name: "Light", r: 0.93, g: 0.72, b: 0.57),
        AvatarSwatch(name: "Medium", r: 0.82, g: 0.58, b: 0.42),
        AvatarSwatch(name: "Tan", r: 0.68, g: 0.45, b: 0.31),
        AvatarSwatch(name: "Deep", r: 0.47, g: 0.30, b: 0.20),
        AvatarSwatch(name: "Rich", r: 0.33, g: 0.20, b: 0.14),
    ]
    static let hairColors: [AvatarSwatch] = [
        AvatarSwatch(name: "Black", r: 0.08, g: 0.07, b: 0.07),
        AvatarSwatch(name: "Brown", r: 0.30, g: 0.19, b: 0.11),
        AvatarSwatch(name: "Blond", r: 0.85, g: 0.68, b: 0.38),
        AvatarSwatch(name: "Red", r: 0.62, g: 0.25, b: 0.12),
        AvatarSwatch(name: "Gray", r: 0.62, g: 0.62, b: 0.64),
        AvatarSwatch(name: "Silver", r: 0.85, g: 0.86, b: 0.88),
    ]
    static let outfitColors: [AvatarSwatch] = [
        AvatarSwatch(name: "Navy", r: 0.07, g: 0.13, b: 0.34),
        AvatarSwatch(name: "Charcoal", r: 0.16, g: 0.17, b: 0.19),
        AvatarSwatch(name: "Black", r: 0.07, g: 0.07, b: 0.08),
        AvatarSwatch(name: "Burgundy", r: 0.38, g: 0.10, b: 0.16),
        AvatarSwatch(name: "Teal", r: 0.05, g: 0.42, b: 0.44),
        AvatarSwatch(name: "Olive", r: 0.35, g: 0.40, b: 0.22),
        AvatarSwatch(name: "Cream", r: 0.92, g: 0.87, b: 0.76),
        AvatarSwatch(name: "Champagne", r: 0.78, g: 0.64, b: 0.40),
    ]
    static let shoeColors: [AvatarSwatch] = [
        AvatarSwatch(name: "White", r: 0.96, g: 0.96, b: 0.96),
        AvatarSwatch(name: "Black", r: 0.08, g: 0.08, b: 0.09),
        AvatarSwatch(name: "Brown", r: 0.38, g: 0.24, b: 0.14),
        AvatarSwatch(name: "Navy", r: 0.07, g: 0.13, b: 0.34),
        AvatarSwatch(name: "Red", r: 0.70, g: 0.12, b: 0.14),
    ]

    /// The presets. Founder is Glenn's look from his
    /// photo (2026-12-18): bald, glasses, light
    /// stubble, navy suit with tie and pocket square,
    /// white sneakers — the creator's first test case.
    static let presets: [AvatarCreatorOptions] = [
        AvatarCreatorOptions(
            presetName: "Founder", skinIndex: 1,
            hairStyle: .bald, hairColorIndex: 4,
            glasses: true, facialHair: .stubble,
            outfit: .suit, outfitColorIndex: 0,
            shoeColorIndex: 0, build: 1.0, height: 1.0),
        AvatarCreatorOptions(
            presetName: "Casual", skinIndex: 2,
            hairStyle: .short, hairColorIndex: 1,
            glasses: false, facialHair: .none,
            outfit: .casual, outfitColorIndex: 4,
            shoeColorIndex: 0, build: 1.0, height: 1.0),
        AvatarCreatorOptions(
            presetName: "Executive", skinIndex: 0,
            hairStyle: .long, hairColorIndex: 0,
            glasses: false, facialHair: .none,
            outfit: .suit, outfitColorIndex: 1,
            shoeColorIndex: 1, build: 0.88, height: 0.97),
    ]
}

// MARK: - Geometry primitives

private struct Vec3 {
    var x: Double
    var y: Double
    var z: Double
    static func + (a: Vec3, b: Vec3) -> Vec3 {
        Vec3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z)
    }
    static func - (a: Vec3, b: Vec3) -> Vec3 {
        Vec3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z)
    }
    static func * (a: Vec3, s: Double) -> Vec3 {
        Vec3(x: a.x * s, y: a.y * s, z: a.z * s)
    }
    var length: Double { (x * x + y * y + z * z).squareRoot() }
    var normalized: Vec3 {
        let l = length
        return l > 0 ? self * (1.0 / l) : Vec3(x: 0, y: 1, z: 0)
    }
    func cross(_ o: Vec3) -> Vec3 {
        Vec3(x: y * o.z - z * o.y,
             y: z * o.x - x * o.z,
             z: x * o.y - y * o.x)
    }
}

private enum VertexTag {
    case none, mouth, eye, brow
}

/// Accumulates one skinned, vertex-colored mesh.
private struct MeshBuilder {
    var positions: [Vec3] = []
    var normals: [Vec3] = []
    var colors: [Vec3] = []
    var joints: [Int] = []
    var indices: [UInt32] = []
    var tags: [VertexTag] = []
    var tagCenters: [Vec3] = []

    mutating func vertex(_ p: Vec3, _ n: Vec3, _ c: AvatarSwatch,
                         bone: Int, tag: VertexTag = .none,
                         center: Vec3 = Vec3(x: 0, y: 0, z: 0)) -> UInt32 {
        positions.append(p)
        normals.append(n.normalized)
        colors.append(Vec3(x: c.r, y: c.g, z: c.b))
        joints.append(bone)
        tags.append(tag)
        tagCenters.append(center)
        return UInt32(positions.count - 1)
    }

    mutating func triangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
        indices.append(contentsOf: [a, b, c])
    }

    mutating func ellipsoid(center: Vec3, radii: Vec3,
                            color: AvatarSwatch, bone: Int,
                            tag: VertexTag = .none) {
        let lon = 18
        let lat = 12
        var grid: [[UInt32]] = []
        for i in 0...lat {
            let phi = Double.pi * Double(i) / Double(lat)
            var row: [UInt32] = []
            for j in 0...lon {
                let theta = 2 * Double.pi * Double(j) / Double(lon)
                let d = Vec3(x: sin(phi) * cos(theta),
                             y: cos(phi),
                             z: sin(phi) * sin(theta))
                let p = Vec3(x: center.x + d.x * radii.x,
                             y: center.y + d.y * radii.y,
                             z: center.z + d.z * radii.z)
                let n = Vec3(x: d.x / max(radii.x, 0.001),
                             y: d.y / max(radii.y, 0.001),
                             z: d.z / max(radii.z, 0.001))
                row.append(vertex(p, n, color, bone: bone,
                                  tag: tag, center: center))
            }
            grid.append(row)
        }
        for i in 0..<lat {
            for j in 0..<lon {
                let a = grid[i][j]
                let b = grid[i][j + 1]
                let c = grid[i + 1][j]
                let d = grid[i + 1][j + 1]
                triangle(a, c, b)
                triangle(b, c, d)
            }
        }
    }

    mutating func cylinder(from: Vec3, to: Vec3, radius: Double,
                           color: AvatarSwatch, bone: Int) {
        let axis = (to - from).normalized
        let helper = abs(axis.y) < 0.9
            ? Vec3(x: 0, y: 1, z: 0) : Vec3(x: 1, y: 0, z: 0)
        let u = axis.cross(helper).normalized
        let v = axis.cross(u).normalized
        let seg = 14
        var ringA: [UInt32] = []
        var ringB: [UInt32] = []
        for j in 0...seg {
            let t = 2 * Double.pi * Double(j) / Double(seg)
            let dir = u * cos(t) + v * sin(t)
            ringA.append(vertex(from + dir * radius, dir,
                                color, bone: bone))
            ringB.append(vertex(to + dir * radius, dir,
                                color, bone: bone))
        }
        for j in 0..<seg {
            triangle(ringA[j], ringB[j], ringA[j + 1])
            triangle(ringA[j + 1], ringB[j], ringB[j + 1])
        }
        // End caps as fans around the axis points.
        let capA = vertex(from, axis * -1, color, bone: bone)
        let capB = vertex(to, axis, color, bone: bone)
        for j in 0..<seg {
            triangle(capA, ringA[j + 1], ringA[j])
            triangle(capB, ringB[j], ringB[j + 1])
        }
    }

    mutating func box(center: Vec3, size: Vec3,
                      color: AvatarSwatch, bone: Int,
                      tag: VertexTag = .none) {
        let h = size * 0.5
        // Six faces: normal, then four corners each.
        let faces: [(Vec3, [Vec3])] = [
            (Vec3(x: 0, y: 0, z: 1), [
                Vec3(x: -h.x, y: -h.y, z: h.z),
                Vec3(x: h.x, y: -h.y, z: h.z),
                Vec3(x: h.x, y: h.y, z: h.z),
                Vec3(x: -h.x, y: h.y, z: h.z)]),
            (Vec3(x: 0, y: 0, z: -1), [
                Vec3(x: h.x, y: -h.y, z: -h.z),
                Vec3(x: -h.x, y: -h.y, z: -h.z),
                Vec3(x: -h.x, y: h.y, z: -h.z),
                Vec3(x: h.x, y: h.y, z: -h.z)]),
            (Vec3(x: 1, y: 0, z: 0), [
                Vec3(x: h.x, y: -h.y, z: h.z),
                Vec3(x: h.x, y: -h.y, z: -h.z),
                Vec3(x: h.x, y: h.y, z: -h.z),
                Vec3(x: h.x, y: h.y, z: h.z)]),
            (Vec3(x: -1, y: 0, z: 0), [
                Vec3(x: -h.x, y: -h.y, z: -h.z),
                Vec3(x: -h.x, y: -h.y, z: h.z),
                Vec3(x: -h.x, y: h.y, z: h.z),
                Vec3(x: -h.x, y: h.y, z: -h.z)]),
            (Vec3(x: 0, y: 1, z: 0), [
                Vec3(x: -h.x, y: h.y, z: h.z),
                Vec3(x: h.x, y: h.y, z: h.z),
                Vec3(x: h.x, y: h.y, z: -h.z),
                Vec3(x: -h.x, y: h.y, z: -h.z)]),
            (Vec3(x: 0, y: -1, z: 0), [
                Vec3(x: -h.x, y: -h.y, z: -h.z),
                Vec3(x: h.x, y: -h.y, z: -h.z),
                Vec3(x: h.x, y: -h.y, z: h.z),
                Vec3(x: -h.x, y: -h.y, z: h.z)]),
        ]
        for (normal, corners) in faces {
            var ids: [UInt32] = []
            for corner in corners {
                ids.append(vertex(center + corner, normal,
                                  color, bone: bone, tag: tag,
                                  center: center))
            }
            triangle(ids[0], ids[1], ids[2])
            triangle(ids[0], ids[2], ids[3])
        }
    }
}

// MARK: - The writer

enum AvatarCreator {
    /// Humanoid rig, T-pose bind, character facing +Z
    /// (VRM 1.0 convention; the stage camera sits at
    /// +Z). World positions in meters; node order is
    /// the joint order. The stage lowers the arms from
    /// T-pose itself.
    private struct Bone {
        let name: String
        let parent: Int?
        let world: Vec3
    }

    private static let bones: [Bone] = [
        Bone(name: "hips", parent: nil,
             world: Vec3(x: 0, y: 0.98, z: 0)),              // 0
        Bone(name: "spine", parent: 0,
             world: Vec3(x: 0, y: 1.12, z: 0)),              // 1
        Bone(name: "chest", parent: 1,
             world: Vec3(x: 0, y: 1.28, z: 0)),              // 2
        Bone(name: "neck", parent: 2,
             world: Vec3(x: 0, y: 1.50, z: 0)),              // 3
        Bone(name: "head", parent: 3,
             world: Vec3(x: 0, y: 1.60, z: 0)),              // 4
        Bone(name: "leftEye", parent: 4,
             world: Vec3(x: 0.038, y: 1.685, z: 0.06)),      // 5
        Bone(name: "rightEye", parent: 4,
             world: Vec3(x: -0.038, y: 1.685, z: 0.06)),     // 6
        Bone(name: "leftShoulder", parent: 2,
             world: Vec3(x: 0.09, y: 1.46, z: 0)),           // 7
        Bone(name: "leftUpperArm", parent: 7,
             world: Vec3(x: 0.22, y: 1.46, z: 0)),           // 8
        Bone(name: "leftLowerArm", parent: 8,
             world: Vec3(x: 0.50, y: 1.46, z: 0)),           // 9
        Bone(name: "leftHand", parent: 9,
             world: Vec3(x: 0.76, y: 1.46, z: 0)),           // 10
        Bone(name: "rightShoulder", parent: 2,
             world: Vec3(x: -0.09, y: 1.46, z: 0)),          // 11
        Bone(name: "rightUpperArm", parent: 11,
             world: Vec3(x: -0.22, y: 1.46, z: 0)),          // 12
        Bone(name: "rightLowerArm", parent: 12,
             world: Vec3(x: -0.50, y: 1.46, z: 0)),          // 13
        Bone(name: "rightHand", parent: 13,
             world: Vec3(x: -0.76, y: 1.46, z: 0)),          // 14
        Bone(name: "leftUpperLeg", parent: 0,
             world: Vec3(x: 0.10, y: 0.94, z: 0)),           // 15
        Bone(name: "leftLowerLeg", parent: 15,
             world: Vec3(x: 0.10, y: 0.50, z: 0)),           // 16
        Bone(name: "leftFoot", parent: 16,
             world: Vec3(x: 0.10, y: 0.08, z: 0)),           // 17
        Bone(name: "rightUpperLeg", parent: 0,
             world: Vec3(x: -0.10, y: 0.94, z: 0)),          // 18
        Bone(name: "rightLowerLeg", parent: 18,
             world: Vec3(x: -0.10, y: 0.50, z: 0)),          // 19
        Bone(name: "rightFoot", parent: 19,
             world: Vec3(x: -0.10, y: 0.08, z: 0)),          // 20
    ]

    private static func boneIndex(_ name: String) -> Int {
        bones.firstIndex { $0.name == name } ?? 0
    }

    /// Expression morph order — the stage drives these
    /// names; binds below use the same order.
    static let expressionNames = [
        "aa", "ih", "ou", "ee", "oh", "blink", "happy",
    ]

    static func makeVRM(_ o: AvatarCreatorOptions) -> Data {
        let skin = AvatarCreatorPalette.skins[
            min(max(o.skinIndex, 0),
                AvatarCreatorPalette.skins.count - 1)]
        let hair = AvatarCreatorPalette.hairColors[
            min(max(o.hairColorIndex, 0),
                AvatarCreatorPalette.hairColors.count - 1)]
        let outfit = AvatarCreatorPalette.outfitColors[
            min(max(o.outfitColorIndex, 0),
                AvatarCreatorPalette.outfitColors.count - 1)]
        let shoes = AvatarCreatorPalette.shoeColors[
            min(max(o.shoeColorIndex, 0),
                AvatarCreatorPalette.shoeColors.count - 1)]
        let white = AvatarSwatch(name: "White",
                                 r: 0.97, g: 0.97, b: 0.96)
        let dark = AvatarSwatch(name: "Gunmetal",
                                r: 0.10, g: 0.10, b: 0.11)
        let lip = AvatarSwatch(name: "Lip",
                               r: 0.62, g: 0.34, b: 0.32)
        let iris = AvatarSwatch(name: "Iris",
                                r: 0.16, g: 0.10, b: 0.06)
        // Trousers read a shade deeper than the top.
        let pants = AvatarSwatch(
            name: "Pants", r: outfit.r * 0.72,
            g: outfit.g * 0.72, b: outfit.b * 0.78)
        // Stubble is skin shadowed by hair color.
        let stubble = AvatarSwatch(
            name: "Stubble",
            r: skin.r * 0.55 + hair.r * 0.45,
            g: skin.g * 0.55 + hair.g * 0.45,
            b: skin.b * 0.55 + hair.b * 0.45)

        let w = min(max(o.build, 0.7), 1.4)
        let head = boneIndex("head")
        let neck = boneIndex("neck")
        let chest = boneIndex("chest")
        let hips = boneIndex("hips")

        var m = MeshBuilder()
        var lenses = MeshBuilder()

        // Head and face.
        m.ellipsoid(center: Vec3(x: 0, y: 1.66, z: 0),
                    radii: Vec3(x: 0.105, y: 0.135, z: 0.11),
                    color: skin, bone: head)
        m.ellipsoid(center: Vec3(x: 0, y: 1.565, z: 0.02),
                    radii: Vec3(x: 0.075, y: 0.07, z: 0.08),
                    color: skin, bone: head)
        for side in [1.0, -1.0] {
            m.ellipsoid(center: Vec3(x: side * 0.105, y: 1.65, z: 0),
                        radii: Vec3(x: 0.02, y: 0.035, z: 0.03),
                        color: skin, bone: head)
            m.ellipsoid(center: Vec3(x: side * 0.038, y: 1.685, z: 0.098),
                        radii: Vec3(x: 0.021, y: 0.016, z: 0.012),
                        color: white, bone: head, tag: .eye)
            m.ellipsoid(center: Vec3(x: side * 0.038, y: 1.685, z: 0.109),
                        radii: Vec3(x: 0.009, y: 0.011, z: 0.006),
                        color: iris, bone: head, tag: .eye)
            m.box(center: Vec3(x: side * 0.04, y: 1.722, z: 0.10),
                  size: Vec3(x: 0.055, y: 0.01, z: 0.012),
                  color: hair, bone: head, tag: .brow)
        }
        m.ellipsoid(center: Vec3(x: 0, y: 1.635, z: 0.115),
                    radii: Vec3(x: 0.022, y: 0.035, z: 0.03),
                    color: skin, bone: head)
        m.ellipsoid(center: Vec3(x: 0, y: 1.585, z: 0.095),
                    radii: Vec3(x: 0.032, y: 0.011, z: 0.014),
                    color: lip, bone: head, tag: .mouth)

        // Facial hair shell over the jaw; the mouth
        // protrudes past it so speech shapes still read.
        if o.facialHair == .stubble {
            m.ellipsoid(center: Vec3(x: 0, y: 1.575, z: 0.01),
                        radii: Vec3(x: 0.088, y: 0.085, z: 0.085),
                        color: stubble, bone: head)
        } else if o.facialHair == .beard {
            m.ellipsoid(center: Vec3(x: 0, y: 1.55, z: 0.015),
                        radii: Vec3(x: 0.095, y: 0.115, z: 0.09),
                        color: hair, bone: head)
        }

        // Hair. Bald is a choice, not a missing part.
        if o.hairStyle == .short || o.hairStyle == .long {
            m.ellipsoid(center: Vec3(x: 0, y: 1.715, z: -0.03),
                        radii: Vec3(x: 0.112, y: 0.12, z: 0.11),
                        color: hair, bone: head)
        }
        if o.hairStyle == .long {
            m.ellipsoid(center: Vec3(x: 0, y: 1.44, z: -0.09),
                        radii: Vec3(x: 0.115, y: 0.30, z: 0.05),
                        color: hair, bone: chest)
            for side in [1.0, -1.0] {
                m.ellipsoid(
                    center: Vec3(x: side * 0.105, y: 1.52, z: -0.01),
                    radii: Vec3(x: 0.035, y: 0.20, z: 0.06),
                    color: hair, bone: head)
            }
        }

        // Glasses: rectangular frames (the Founder
        // photo), bridge, temples to the ears; lenses
        // ride a transparent second mesh.
        if o.glasses {
            for side in [1.0, -1.0] {
                let cx = side * 0.04
                let z = 0.128
                m.box(center: Vec3(x: cx, y: 1.715, z: z),
                      size: Vec3(x: 0.078, y: 0.008, z: 0.008),
                      color: dark, bone: head)
                m.box(center: Vec3(x: cx, y: 1.655, z: z),
                      size: Vec3(x: 0.078, y: 0.008, z: 0.008),
                      color: dark, bone: head)
                m.box(center: Vec3(x: cx - 0.037, y: 1.685, z: z),
                      size: Vec3(x: 0.008, y: 0.064, z: 0.008),
                      color: dark, bone: head)
                m.box(center: Vec3(x: cx + 0.037, y: 1.685, z: z),
                      size: Vec3(x: 0.008, y: 0.064, z: 0.008),
                      color: dark, bone: head)
                m.cylinder(from: Vec3(x: side * 0.079, y: 1.71, z: z),
                           to: Vec3(x: side * 0.105, y: 1.68, z: 0.0),
                           radius: 0.004, color: dark, bone: head)
                lenses.box(center: Vec3(x: cx, y: 1.685, z: z),
                           size: Vec3(x: 0.07, y: 0.054, z: 0.002),
                           color: white, bone: head)
            }
            m.box(center: Vec3(x: 0, y: 1.705, z: 0.128),
                  size: Vec3(x: 0.026, y: 0.007, z: 0.008),
                  color: dark, bone: head)
        }

        // Neck and torso.
        m.cylinder(from: Vec3(x: 0, y: 1.46, z: 0),
                   to: Vec3(x: 0, y: 1.58, z: 0),
                   radius: 0.045, color: skin, bone: neck)
        m.ellipsoid(center: Vec3(x: 0, y: 1.22, z: 0),
                    radii: Vec3(x: 0.20 * w, y: 0.30, z: 0.115),
                    color: outfit, bone: chest)
        m.ellipsoid(center: Vec3(x: 0, y: 1.04, z: 0),
                    radii: Vec3(x: 0.185 * w, y: 0.16, z: 0.12),
                    color: outfit, bone: hips)
        m.ellipsoid(center: Vec3(x: 0, y: 0.97, z: 0),
                    radii: Vec3(x: 0.17 * w, y: 0.13, z: 0.11),
                    color: pants, bone: hips)

        if o.outfit == .suit {
            // Shirt front, tie, pocket square, buttons.
            m.box(center: Vec3(x: 0, y: 1.34, z: 0.10),
                  size: Vec3(x: 0.11, y: 0.30, z: 0.035),
                  color: white, bone: chest)
            m.box(center: Vec3(x: 0, y: 1.30, z: 0.122),
                  size: Vec3(x: 0.045, y: 0.34, z: 0.015),
                  color: pants, bone: chest)
            m.box(center: Vec3(x: 0, y: 1.468, z: 0.118),
                  size: Vec3(x: 0.05, y: 0.06, z: 0.02),
                  color: pants, bone: chest)
            m.box(center: Vec3(x: 0.105 * w, y: 1.365, z: 0.105),
                  size: Vec3(x: 0.05, y: 0.035, z: 0.015),
                  color: white, bone: chest)
            for y in [1.14, 1.06] {
                m.ellipsoid(center: Vec3(x: 0.045, y: y, z: 0.125),
                            radii: Vec3(x: 0.012, y: 0.012, z: 0.008),
                            color: dark, bone: chest)
            }
        } else {
            // Casual: a lighter chest panel reads as a
            // tee under an open top.
            let tee = AvatarSwatch(
                name: "Tee",
                r: min(outfit.r + 0.35, 1),
                g: min(outfit.g + 0.35, 1),
                b: min(outfit.b + 0.35, 1))
            m.box(center: Vec3(x: 0, y: 1.30, z: 0.10),
                  size: Vec3(x: 0.16 * w, y: 0.36, z: 0.035),
                  color: tee, bone: chest)
        }

        // Arms and legs, both sides.
        for side in [1.0, -1.0] {
            let upper = boneIndex(side > 0 ? "leftUpperArm"
                                           : "rightUpperArm")
            let lower = boneIndex(side > 0 ? "leftLowerArm"
                                           : "rightLowerArm")
            let hand = boneIndex(side > 0 ? "leftHand"
                                          : "rightHand")
            let thigh = boneIndex(side > 0 ? "leftUpperLeg"
                                           : "rightUpperLeg")
            let shin = boneIndex(side > 0 ? "leftLowerLeg"
                                          : "rightLowerLeg")
            let foot = boneIndex(side > 0 ? "leftFoot"
                                          : "rightFoot")
            m.ellipsoid(center: Vec3(x: side * 0.20 * w, y: 1.44, z: 0),
                        radii: Vec3(x: 0.085 * w, y: 0.075, z: 0.085),
                        color: outfit, bone: upper)
            m.cylinder(from: Vec3(x: side * 0.22, y: 1.46, z: 0),
                       to: Vec3(x: side * 0.50, y: 1.46, z: 0),
                       radius: 0.062 * w, color: outfit,
                       bone: upper)
            m.cylinder(from: Vec3(x: side * 0.50, y: 1.46, z: 0),
                       to: Vec3(x: side * 0.76, y: 1.46, z: 0),
                       radius: 0.052 * w,
                       color: o.outfit == .suit ? outfit : skin,
                       bone: lower)
            m.ellipsoid(center: Vec3(x: side * 0.82, y: 1.46, z: 0),
                        radii: Vec3(x: 0.07, y: 0.035, z: 0.045),
                        color: skin, bone: hand)
            m.cylinder(from: Vec3(x: side * 0.10, y: 0.94, z: 0),
                       to: Vec3(x: side * 0.10, y: 0.50, z: 0),
                       radius: 0.085 * w, color: pants,
                       bone: thigh)
            m.cylinder(from: Vec3(x: side * 0.10, y: 0.50, z: 0),
                       to: Vec3(x: side * 0.10, y: 0.10, z: 0),
                       radius: 0.06 * w, color: pants,
                       bone: shin)
            m.box(center: Vec3(x: side * 0.10, y: 0.045, z: 0.05),
                  size: Vec3(x: 0.11, y: 0.09, z: 0.27),
                  color: shoes, bone: foot)
            m.ellipsoid(center: Vec3(x: side * 0.10, y: 0.04, z: 0.17),
                        radii: Vec3(x: 0.055, y: 0.04, z: 0.05),
                        color: shoes, bone: foot)
        }

        return assemble(mesh: m, lenses: lenses, options: o)
    }

    /// Expression deltas from vertex tags: mouth
    /// shapes for speech, eyelids for blink, corners
    /// up for happy. Deltas in meters, pre-height-scale.
    private static func morphDeltas(
        _ m: MeshBuilder, name: String
    ) -> [Vec3] {
        m.positions.enumerated().map { i, p in
            let center = m.tagCenters[i]
            switch (name, m.tags[i]) {
            case ("aa", .mouth):
                let lower = p.y < center.y
                return Vec3(x: (p.x - center.x) * 0.4,
                            y: lower ? -0.030 : 0.006,
                            z: 0.004)
            case ("ih", .mouth):
                return Vec3(x: (p.x - center.x) * 0.9,
                            y: (p.y - center.y) * -0.4, z: 0)
            case ("ou", .mouth):
                return Vec3(x: (p.x - center.x) * -0.55,
                            y: (p.y - center.y) * -0.2, z: 0.022)
            case ("ee", .mouth):
                return Vec3(x: (p.x - center.x) * 0.8,
                            y: p.y < center.y ? -0.010 : 0.002,
                            z: 0)
            case ("oh", .mouth):
                return Vec3(x: (p.x - center.x) * -0.25,
                            y: p.y < center.y ? -0.020 : 0.008,
                            z: 0.012)
            case ("blink", .eye):
                return Vec3(x: 0,
                            y: (center.y - p.y) * 0.92
                                - 0.004,
                            z: -0.002)
            case ("happy", .mouth):
                let corner = abs(p.x - center.x) / 0.032
                return Vec3(x: (p.x - center.x) * 0.35,
                            y: 0.012 * corner, z: 0.002)
            case ("happy", .brow):
                return Vec3(x: 0, y: 0.006, z: 0)
            default:
                return Vec3(x: 0, y: 0, z: 0)
            }
        }
    }

    // MARK: GLB assembly

    private static func assemble(mesh: MeshBuilder,
                                 lenses: MeshBuilder,
                                 options o: AvatarCreatorOptions)
        -> Data {
        let h = min(max(o.height, 0.85), 1.15)
        var bin = Data()
        var bufferViews: [[String: Any]] = []
        var accessors: [[String: Any]] = []

        func addView(_ data: Data) -> Int {
            while bin.count % 4 != 0 { bin.append(0) }
            let offset = bin.count
            bin.append(data)
            bufferViews.append([
                "buffer": 0, "byteOffset": offset,
                "byteLength": data.count,
            ])
            return bufferViews.count - 1
        }
        func floatData(_ values: [Float]) -> Data {
            values.withUnsafeBufferPointer { Data(buffer: $0) }
        }
        func vec3Accessor(_ values: [Vec3], scale: Double,
                          withBounds: Bool) -> Int {
            var flat: [Float] = []
            flat.reserveCapacity(values.count * 3)
            var lo = Vec3(x: 1e9, y: 1e9, z: 1e9)
            var hi = Vec3(x: -1e9, y: -1e9, z: -1e9)
            for v in values {
                let s = v * scale
                flat.append(contentsOf: [Float(s.x), Float(s.y),
                                         Float(s.z)])
                lo = Vec3(x: min(lo.x, s.x), y: min(lo.y, s.y),
                          z: min(lo.z, s.z))
                hi = Vec3(x: max(hi.x, s.x), y: max(hi.y, s.y),
                          z: max(hi.z, s.z))
            }
            var accessor: [String: Any] = [
                "bufferView": addView(floatData(flat)),
                "componentType": 5126, "count": values.count,
                "type": "VEC3",
            ]
            if withBounds {
                accessor["min"] = [lo.x, lo.y, lo.z]
                accessor["max"] = [hi.x, hi.y, hi.z]
            }
            accessors.append(accessor)
            return accessors.count - 1
        }
        func meshPrimitive(_ m: MeshBuilder, material: Int,
                           withMorphs: Bool) -> [String: Any] {
            var jointFlat: [UInt16] = []
            var weightFlat: [Float] = []
            for joint in m.joints {
                jointFlat.append(contentsOf: [
                    UInt16(joint), 0, 0, 0])
                weightFlat.append(contentsOf: [1, 0, 0, 0])
            }
            let jointData = jointFlat.withUnsafeBufferPointer {
                Data(buffer: $0)
            }
            let indexData = m.indices.withUnsafeBufferPointer {
                Data(buffer: $0)
            }
            accessors.append([
                "bufferView": addView(jointData),
                "componentType": 5123, "count": m.joints.count,
                "type": "VEC4",
            ])
            let jointsAccessor = accessors.count - 1
            accessors.append([
                "bufferView": addView(floatData(weightFlat)),
                "componentType": 5126, "count": m.joints.count,
                "type": "VEC4",
            ])
            let weightsAccessor = accessors.count - 1
            accessors.append([
                "bufferView": addView(indexData),
                "componentType": 5125, "count": m.indices.count,
                "type": "SCALAR",
            ])
            let indexAccessor = accessors.count - 1
            var primitive: [String: Any] = [
                "attributes": [
                    "POSITION": vec3Accessor(m.positions, scale: h,
                                             withBounds: true),
                    "NORMAL": vec3Accessor(m.normals, scale: 1,
                                           withBounds: false),
                    "COLOR_0": vec3Accessor(m.colors, scale: 1,
                                            withBounds: false),
                    "JOINTS_0": jointsAccessor,
                    "WEIGHTS_0": weightsAccessor,
                ],
                "indices": indexAccessor,
                "material": material,
                "mode": 4,
            ]
            if withMorphs {
                primitive["targets"] = expressionNames.map { name in
                    ["POSITION": vec3Accessor(
                        morphDeltas(m, name: name), scale: h,
                        withBounds: true)]
                }
            }
            return primitive
        }

        let bodyPrimitive = meshPrimitive(mesh, material: 0,
                                          withMorphs: true)
        // No glasses, no lens mesh at all — an empty
        // primitive (zero-length buffer views) is a
        // loader hazard for no benefit.
        let hasLenses = !lenses.positions.isEmpty
        let lensPrimitive: [String: Any]? = hasLenses
            ? meshPrimitive(lenses, material: 1,
                            withMorphs: false)
            : nil

        // Inverse bind matrices: bones are translation-
        // only, so each is a pure -world translation
        // (column-major, as glTF stores matrices).
        var ibm: [Float] = []
        for bone in bones {
            let wpos = bone.world * h
            ibm.append(contentsOf: [
                1, 0, 0, 0,
                0, 1, 0, 0,
                0, 0, 1, 0,
                Float(-wpos.x), Float(-wpos.y), Float(-wpos.z), 1,
            ])
        }
        accessors.append([
            "bufferView": addView(floatData(ibm)),
            "componentType": 5126, "count": bones.count,
            "type": "MAT4",
        ])
        let ibmAccessor = accessors.count - 1

        // Nodes: bones first (index = joint order),
        // then the two mesh nodes.
        let bodyNode = bones.count
        let lensNode = bones.count + 1
        var nodes: [[String: Any]] = bones.enumerated().map {
            index, bone in
            let parentWorld = bone.parent.map { bones[$0].world }
                ?? Vec3(x: 0, y: 0, z: 0)
            let rel = (bone.world - parentWorld) * h
            var node: [String: Any] = [
                "name": bone.name,
                "translation": [rel.x, rel.y, rel.z],
            ]
            let children = bones.enumerated()
                .filter { $0.element.parent == index }
                .map { $0.offset }
            if !children.isEmpty { node["children"] = children }
            return node
        }
        nodes.append(["name": "Body", "mesh": 0, "skin": 0])
        if hasLenses {
            nodes.append(["name": "Lenses", "mesh": 1, "skin": 0])
        }
        var meshes: [[String: Any]] = [[
            "name": "Body",
            "primitives": [bodyPrimitive],
            "extras": ["targetNames": expressionNames],
        ]]
        if let lensPrimitive {
            meshes.append([
                "name": "Lenses",
                "primitives": [lensPrimitive],
            ])
        }

        var humanBones: [String: Any] = [:]
        for (index, bone) in bones.enumerated() {
            humanBones[bone.name] = ["node": index]
        }
        var preset: [String: Any] = [:]
        for (index, name) in expressionNames.enumerated() {
            preset[name] = [
                "morphTargetBinds": [[
                    "node": bodyNode, "index": index,
                    "weight": 1.0,
                ]],
                "isBinary": false,
                "overrideBlink": "none",
                "overrideLookAt": "none",
                "overrideMouth": "none",
            ]
        }

        let gltf: [String: Any] = [
            "asset": [
                "version": "2.0",
                "generator": "GUS Avatar Creator (StarTek)",
            ],
            "extensionsUsed": ["VRMC_vrm"],
            "extensions": [
                "VRMC_vrm": [
                    "specVersion": "1.0",
                    "meta": [
                        "name": "My GUS Avatar",
                        "version": "1.0",
                        "authors": ["StarTek"],
                        "copyrightInformation":
                            "Made with GUS Avatar Creator. "
                            + "Fully original meshes; the "
                            + "avatar is yours to use "
                            + "commercially.",
                        "licenseUrl":
                            "https://vrm.dev/licenses/1.0/",
                        "avatarPermission": "everyone",
                        "allowExcessivelyViolentUsage": false,
                        "allowExcessivelySexualUsage": false,
                        "commercialUsage": "corporation",
                        "allowPoliticalOrReligiousUsage": false,
                        "allowAntisocialOrHateUsage": false,
                        "creditNotation": "unnecessary",
                        "allowRedistribution": true,
                        "modification":
                            "allowModificationRedistribution",
                    ],
                    "humanoid": ["humanBones": humanBones],
                    "expressions": ["preset": preset],
                ],
            ],
            "scene": 0,
            "scenes": [[
                "name": "Scene",
                "nodes": hasLenses
                    ? [0, bodyNode, lensNode] : [0, bodyNode],
            ]],
            "nodes": nodes,
            "meshes": meshes,
            "materials": [
                [
                    "name": "Avatar",
                    "doubleSided": true,
                    "pbrMetallicRoughness": [
                        "baseColorFactor": [1, 1, 1, 1],
                        "roughnessFactor": 0.75,
                        "metallicFactor": 0,
                    ],
                ],
                [
                    "name": "Lenses",
                    "doubleSided": true,
                    "alphaMode": "BLEND",
                    "pbrMetallicRoughness": [
                        "baseColorFactor": [0.85, 0.92, 1, 0.22],
                        "roughnessFactor": 0.15,
                        "metallicFactor": 0,
                    ],
                ],
            ],
            "skins": [[
                "name": "Humanoid",
                "joints": Array(0..<bones.count),
                "inverseBindMatrices": ibmAccessor,
                "skeleton": 0,
            ]],
            "accessors": accessors,
            "bufferViews": bufferViews,
            "buffers": [["byteLength": bin.count]],
        ]

        let json = (try? JSONSerialization.data(
            withJSONObject: gltf, options: [.sortedKeys]))
            ?? Data("{}".utf8)
        // GLB: header, JSON chunk (space-padded), BIN
        // chunk (zero-padded), each 4-byte aligned.
        var out = Data()
        func appendUInt32(_ value: UInt32) {
            var v = value.littleEndian
            out.append(Data(bytes: &v, count: 4))
        }
        let jsonPadded = json.count + (4 - json.count % 4) % 4
        let binPadded = bin.count + (4 - bin.count % 4) % 4
        out.append(Data("glTF".utf8))
        appendUInt32(2)
        appendUInt32(UInt32(12 + 8 + jsonPadded + 8 + binPadded))
        appendUInt32(UInt32(jsonPadded))
        out.append(Data("JSON".utf8))
        out.append(json)
        out.append(Data(repeating: 0x20,
                        count: jsonPadded - json.count))
        appendUInt32(UInt32(binPadded))
        out.append(Data("BIN\0".utf8))
        out.append(bin)
        out.append(Data(repeating: 0, count: binPadded - bin.count))
        return out
    }
}
