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

struct AvatarSwatch: Equatable, Identifiable, Sendable {
    let name: String
    let r: Double
    let g: Double
    let b: Double
    var id: String { name }
}

enum AvatarHairStyle: String, CaseIterable, Identifiable, Sendable {
    case bald = "Bald"
    case short = "Short"
    case long = "Long"
    var id: String { rawValue }
}

enum AvatarFacialHair: String, CaseIterable, Identifiable, Sendable {
    case none = "None"
    case stubble = "Stubble"
    case beard = "Beard"
    var id: String { rawValue }
}

enum AvatarOutfit: String, CaseIterable, Identifiable, Sendable {
    case suit = "Suit"
    case casual = "Casual"
    var id: String { rawValue }
}

/// The avatar's greeting move (v0.94.7, the Mac
/// stepped creator's Action step): chosen at creation
/// and stored in the .vrm's asset extras as
/// "gusAction", so the choice travels with the file.
/// Raw values are the plain stored words.
enum AvatarAction: String, CaseIterable, Identifiable, Sendable {
    case idle
    case wave
    case bow
    case nod
    case spin
    case turnAround
    case jump
    case dance
    var id: String { rawValue }
}

struct AvatarCreatorOptions: Equatable, Sendable {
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
    /// Front photo as JPEG (v0.94.3), textured onto
    /// the front of the head for real likeness. The
    /// photo is embedded in the .vrm the operator
    /// makes — it never leaves the phone unless they
    /// export the avatar themselves.
    var facePhotoJPEG: Data? = nil
    /// Side photos (v0.94.6), textured onto the sides
    /// of the head the same way. PNG or JPEG bytes;
    /// the writer sniffs the magic for the mime type.
    var leftPhotoJPEG: Data? = nil
    var rightPhotoJPEG: Data? = nil
    /// Greeting move stored with the avatar
    /// (v0.94.7); presets keep the calm default.
    var action: AvatarAction = .idle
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
    case none, mouth, eye, brow, photoMouth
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
    var uvs: [(Double, Double)] = []

    mutating func vertex(_ p: Vec3, _ n: Vec3, _ c: AvatarSwatch,
                         bone: Int, tag: VertexTag = .none,
                         center: Vec3 = Vec3(x: 0, y: 0, z: 0),
                         uv: (Double, Double) = (0, 0)) -> UInt32 {
        positions.append(p)
        normals.append(n.normalized)
        // v0.94.14: palette is sRGB, glTF vertex colors are linear — writing raw made navy render light blue and white shoes grey.
        colors.append(Vec3(x: pow(c.r, 2.2), y: pow(c.g, 2.2), z: pow(c.b, 2.2)))
        joints.append(bone)
        tags.append(tag)
        tagCenters.append(center)
        uvs.append(uv)
        return UInt32(positions.count - 1)
    }

    /// Front-of-head patch carrying the operator's
    /// front photo (v0.94.3): an ellipsoid segment
    /// facing +Z, UV-mapped so the photo's face lands
    /// on the model's face. Slightly proud of the
    /// head shell so it never z-fights.
    mutating func facePatch(center: Vec3, radii: Vec3,
                            bone: Int,
                            thetaCenter: Double = Double.pi / 2,
                            thetaSpan: Double = 1.76,
                            phi0: Double = 0.45,
                            phi1: Double = 2.30,
                            tagMouth: Bool = false) {
        let white = AvatarSwatch(name: "White",
                                 r: 1, g: 1, b: 1)
        let lon = 32
        let lat = 24
        let theta0 = thetaCenter - thetaSpan / 2
        let theta1 = thetaCenter + thetaSpan / 2
        var grid: [[UInt32]] = []
        for i in 0...lat {
            let phi = phi0 + (phi1 - phi0)
                * Double(i) / Double(lat)
            var row: [UInt32] = []
            for j in 0...lon {
                let theta = theta0 + (theta1 - theta0)
                    * Double(j) / Double(lon)
                let d = Vec3(x: sin(phi) * cos(theta),
                             y: cos(phi),
                             z: sin(phi) * sin(theta))
                let p = Vec3(x: center.x + d.x * radii.x,
                             y: center.y + d.y * radii.y,
                             z: center.z + d.z * radii.z)
                let n = Vec3(x: d.x / max(radii.x, 0.001),
                             y: d.y / max(radii.y, 0.001),
                             z: d.z / max(radii.z, 0.001))
                let u = Double(j) / Double(lon)
                let v = Double(i) / Double(lat)
                // Photo-mouth region (v0.94.10): the
                // vertices over the photo's mouth carry
                // a subtle speech morph, so lip-sync
                // moves the photo itself instead of a
                // modeled mouth disc floating below it
                // (Glenn's 19:19 field shot).
                let isMouth = tagMouth
                    && abs(u - 0.5) < 0.17
                    && v > 0.68 && v < 0.88
                row.append(vertex(
                    p, n, white, bone: bone,
                    tag: isMouth ? .photoMouth : .none,
                    center: Vec3(x: 0, y: 1.602, z: 0.10),
                    uv: (u, v)))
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

    mutating func triangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
        indices.append(contentsOf: [a, b, c])
    }

    mutating func ellipsoid(center: Vec3, radii: Vec3,
                            color: AvatarSwatch, bone: Int,
                            tag: VertexTag = .none) {
        let lon = 36
        let lat = 26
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
                           color: AvatarSwatch, bone: Int,
                           radiusEnd: Double? = nil) {
        let axis = (to - from).normalized
        let helper = abs(axis.y) < 0.9
            ? Vec3(x: 0, y: 1, z: 0) : Vec3(x: 1, y: 0, z: 0)
        let u = axis.cross(helper).normalized
        let v = axis.cross(u).normalized
        let seg = 28
        var ringA: [UInt32] = []
        var ringB: [UInt32] = []
        for j in 0...seg {
            let t = 2 * Double.pi * Double(j) / Double(seg)
            let dir = u * cos(t) + v * sin(t)
            ringA.append(vertex(from + dir * radius, dir,
                                color, bone: bone))
            ringB.append(vertex(to + dir * (radiusEnd ?? radius), dir,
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
            guard ids.count == 4 else { continue }
            triangle(ids[0], ids[1], ids[2])
            triangle(ids[0], ids[2], ids[3])
        }
    }

    /// A continuous tapered form of elliptical rings
    /// (v0.94.7): the torso and hips as ONE surface
    /// each, profiled shoulder-to-hem, instead of
    /// stacked ellipsoids that read as segmented
    /// Michelin rings in Glenn's full-body shot.
    /// Profile rows are (height, half-width, depth),
    /// bottom first; caps fan to the axis.
    mutating func lathe(
        profile: [(y: Double, rx: Double, rz: Double)],
        color: AvatarSwatch, bone: Int
    ) {
        let seg = 36
        var rings: [[UInt32]] = []
        for row in profile {
            var ring: [UInt32] = []
            for j in 0...seg {
                let t = 2 * Double.pi * Double(j)
                    / Double(seg)
                let p = Vec3(x: cos(t) * row.rx,
                             y: row.y,
                             z: sin(t) * row.rz)
                let n = Vec3(x: cos(t) / max(row.rx, 0.001),
                             y: 0,
                             z: sin(t) / max(row.rz, 0.001))
                let shade = 0.90 + 0.10 * max(0, sin(t))
                ring.append(vertex(p, n, AvatarSwatch(name: color.name, r: min(color.r*shade,1), g: min(color.g*shade,1), b: min(color.b*shade,1)), bone: bone))
            }
            rings.append(ring)
        }
        for i in 0..<(rings.count - 1) {
            for j in 0..<seg {
                triangle(rings[i][j], rings[i + 1][j],
                         rings[i][j + 1])
                triangle(rings[i][j + 1],
                         rings[i + 1][j],
                         rings[i + 1][j + 1])
            }
        }
        if let first = profile.first,
           let last = profile.last,
           let bottom = rings.first,
           let top = rings.last {
            let capB = vertex(
                Vec3(x: 0, y: first.y, z: 0),
                Vec3(x: 0, y: -1, z: 0),
                color, bone: bone)
            let capT = vertex(
                Vec3(x: 0, y: last.y, z: 0),
                Vec3(x: 0, y: 1, z: 0),
                color, bone: bone)
            for j in 0..<seg {
                triangle(capB, bottom[j + 1], bottom[j])
                triangle(capT, top[j], top[j + 1])
            }
        }
    }

    /// A front panel following the chest curve
    /// (v0.94.7): rows of (height, half-width, edge
    /// depth, center depth) with a center column, so
    /// the shirt V, tie, and tee hug the torso
    /// instead of floating as flat slabs whose edges
    /// read as two white stripes. Rows top first;
    /// a zero half-width row is the V point.
    mutating func frontStrip(
        rows: [(y: Double, halfWidth: Double,
                edgeZ: Double, centerZ: Double)],
        color: AvatarSwatch, bone: Int
    ) {
        var grid: [[UInt32]] = []
        for row in rows {
            let normal = Vec3(x: 0, y: 0, z: 1)
            grid.append([
                vertex(Vec3(x: -row.halfWidth, y: row.y,
                            z: row.edgeZ),
                       normal, color, bone: bone),
                vertex(Vec3(x: 0, y: row.y,
                            z: row.centerZ),
                       normal, color, bone: bone),
                vertex(Vec3(x: row.halfWidth, y: row.y,
                            z: row.edgeZ),
                       normal, color, bone: bone),
            ])
        }
        for i in 0..<(grid.count - 1) {
            for j in 0..<2 {
                triangle(grid[i][j], grid[i + 1][j],
                         grid[i][j + 1])
                triangle(grid[i][j + 1],
                         grid[i + 1][j],
                         grid[i + 1][j + 1])
            }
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

    /// GLB is the same glTF minus VRMC_vrm (v0.94.14): format conversion creates no quality — mesh/materials do — but GLB tools can open it.
    static func makeGLB(_ o: AvatarCreatorOptions) -> Data { make(o, vrm: false) }
    static func makeVRM(_ o: AvatarCreatorOptions) -> Data { make(o, vrm: true) }
    private static func make(_ o: AvatarCreatorOptions, vrm: Bool) -> Data {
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
        var face = MeshBuilder()
        var leftFace = MeshBuilder()
        var rightFace = MeshBuilder()
        if o.facePhotoJPEG != nil {
            // v0.94.10: the patch covers the front of
            // the head — wider and taller than the
            // v0.94.6 patch, which left a pale shell
            // halo around the photo (Glenn's shot).
            face.facePatch(
                center: Vec3(x: 0, y: 1.675, z: 0),
                radii: Vec3(x: 0.109, y: 0.138, z: 0.116),
                bone: head, thetaSpan: 2.35,
                phi0: 0.30, phi1: 2.45,
                tagMouth: true)
        }
        // Side photo patches (v0.94.6): angled around
        // the head so turning shows profile likeness,
        // slightly under the front patch radius so
        // overlaps never z-fight.
        if o.leftPhotoJPEG != nil {
            leftFace.facePatch(
                center: Vec3(x: 0, y: 1.675, z: 0),
                radii: Vec3(x: 0.106, y: 0.134, z: 0.112),
                bone: head,
                thetaCenter: Double.pi / 2 + 0.98,
                thetaSpan: 1.05)
        }
        if o.rightPhotoJPEG != nil {
            rightFace.facePatch(
                center: Vec3(x: 0, y: 1.675, z: 0),
                radii: Vec3(x: 0.106, y: 0.134, z: 0.112),
                bone: head,
                thetaCenter: Double.pi / 2 - 0.98,
                thetaSpan: 1.05)
        }

        // Head and face (v0.94.7 proportions: head
        // height 0.264 m, ~1/7 of the ~1.81 m figure
        // — Glenn's full-body field shot read the
        // v0.94.1 head small against the torso, so
        // the head grew and the torso narrowed).
        let headRadii = Vec3(x: 0.110, y: 0.140, z: 0.114)
        let hasPhoto = o.facePhotoJPEG != nil
        // With a photo, the shell under its feathered
        // edge sits a shade deeper than skin, so the
        // blend reads as shadow, not a pale halo.
        let shell = hasPhoto
            ? AvatarSwatch(name: "Shell",
                           r: skin.r * 0.88,
                           g: skin.g * 0.86,
                           b: skin.b * 0.84)
            : skin
        m.ellipsoid(center: Vec3(x: 0, y: 1.675, z: 0),
                    radii: headRadii,
                    color: shell, bone: head)
        // Jaw/neck continuous with the head (v0.94.10):
        // smaller, higher, same tone — the old jaw
        // block read as a brown collar under the photo.
        m.ellipsoid(center: Vec3(x: 0, y: 1.595, z: 0.010),
                    radii: Vec3(x: 0.068, y: 0.062, z: 0.074),
                    color: shell, bone: head)
        for side in [1.0, -1.0] {
            m.ellipsoid(center: Vec3(x: side * 0.102, y: 1.66, z: 0),
                        radii: Vec3(x: 0.012, y: 0.024, z: 0.020),
                        color: shell, bone: head)
            // With a front photo the photo carries the
            // eyes, brows, and nose; modeled ones would
            // poke through it. The mouth stays modeled
            // below the patch so lips still move.
            if hasPhoto { continue }
            m.ellipsoid(center: Vec3(x: side * 0.038, y: 1.69, z: 0.096),
                        radii: Vec3(x: 0.017, y: 0.012, z: 0.009),
                        color: white, bone: head, tag: .eye)
            m.ellipsoid(center: Vec3(x: side * 0.038, y: 1.69, z: 0.104),
                        radii: Vec3(x: 0.007, y: 0.0085, z: 0.005),
                        color: iris, bone: head, tag: .eye)
            m.box(center: Vec3(x: side * 0.040, y: 1.725, z: 0.098),
                  size: Vec3(x: 0.048, y: 0.007, z: 0.010),
                  color: hair, bone: head, tag: .brow)
        }
        if !hasPhoto {
            m.ellipsoid(center: Vec3(x: 0, y: 1.640, z: 0.108),
                        radii: Vec3(x: 0.017, y: 0.030, z: 0.026),
                        color: skin, bone: head)
        }
        if !hasPhoto {
            m.ellipsoid(center: Vec3(x: 0, y: 1.588, z: 0.090),
                        radii: Vec3(x: 0.028, y: 0.008, z: 0.010),
                        color: lip, bone: head, tag: .mouth)
        }

        // Facial hair shell over the jaw; the mouth
        // protrudes past it so speech shapes still read.
        if hasPhoto {
            // The photo carries its own stubble/beard;
            // a modeled shell under it read as a brown
            // block (v0.94.10).
        } else if o.facialHair == .stubble {
            m.ellipsoid(center: Vec3(x: 0, y: 1.583, z: 0.004),
                        radii: Vec3(x: 0.080, y: 0.078, z: 0.082),
                        color: stubble, bone: head)
        } else if o.facialHair == .beard {
            m.ellipsoid(center: Vec3(x: 0, y: 1.556, z: 0.008),
                        radii: Vec3(x: 0.086, y: 0.108, z: 0.088),
                        color: hair, bone: head)
        }

        // Hair. Bald is a choice, not a missing part.
        if o.hairStyle == .short || o.hairStyle == .long {
            m.ellipsoid(center: Vec3(x: 0, y: 1.72, z: -0.028),
                        radii: Vec3(x: 0.110, y: 0.118, z: 0.112),
                        color: hair, bone: head)
        }
        if o.hairStyle == .long {
            m.ellipsoid(center: Vec3(x: 0, y: 1.44, z: -0.085),
                        radii: Vec3(x: 0.102, y: 0.30, z: 0.045),
                        color: hair, bone: chest)
            for side in [1.0, -1.0] {
                m.ellipsoid(
                    center: Vec3(x: side * 0.104, y: 1.52, z: -0.01),
                    radii: Vec3(x: 0.030, y: 0.20, z: 0.055),
                    color: hair, bone: head)
            }
        }

        // Glasses: rectangular frames (the Founder
        // photo), bridge, temples to the ears; lenses
        // ride a transparent second mesh. Thinner
        // bars (v0.94.7 — the field shot's frames
        // read boxy over the photo) centered on the
        // eye line y 1.692 so they sit on the photo's
        // eyes, not above them.
        // v0.94.10: never model glasses over a front
        // photo — Glenn's shot showed DOUBLE glasses,
        // the photo's own plus boxy modeled frames.
        // The toggle still rules preset-only avatars.
        if o.glasses && !hasPhoto {
            for side in [1.0, -1.0] {
                let cx = side * 0.038
                let z = 0.108
                m.box(center: Vec3(x: cx, y: 1.714, z: z),
                      size: Vec3(x: 0.058, y: 0.0035, z: 0.004),
                      color: dark, bone: head)
                m.box(center: Vec3(x: cx, y: 1.670, z: z),
                      size: Vec3(x: 0.058, y: 0.0035, z: 0.004),
                      color: dark, bone: head)
                m.box(center: Vec3(x: cx - 0.027, y: 1.692, z: z),
                      size: Vec3(x: 0.0035, y: 0.046, z: 0.004),
                      color: dark, bone: head)
                m.box(center: Vec3(x: cx + 0.027, y: 1.692, z: z),
                      size: Vec3(x: 0.0035, y: 0.046, z: 0.004),
                      color: dark, bone: head)
                m.cylinder(from: Vec3(x: side * 0.067, y: 1.708, z: z),
                           to: Vec3(x: side * 0.104, y: 1.675, z: 0.0),
                           radius: 0.0025, color: dark, bone: head)
                lenses.box(center: Vec3(x: cx, y: 1.692, z: z),
                           size: Vec3(x: 0.052, y: 0.040, z: 0.002),
                           color: white, bone: head)
            }
            m.box(center: Vec3(x: 0, y: 1.704, z: 0.108),
                  size: Vec3(x: 0.020, y: 0.0035, z: 0.004),
                  color: dark, bone: head)
        }

        // Neck and torso.
        m.cylinder(from: Vec3(x: 0, y: 1.46, z: 0),
                   to: Vec3(x: 0, y: 1.58, z: 0),
                   radius: 0.038, color: shell, bone: neck)
        // Continuous tapered torso (v0.94.7): ONE
        // lathed surface, shoulders 0.344 m wide at
        // build 1.0 narrowing to a 0.276 m waist —
        // the stacked ellipsoids read segmented and
        // too wide in Glenn's full-body shot. Hips
        // are their own narrower lathe under the hem.
        m.lathe(profile: [
            (y: 0.955, rx: 0.146 * w, rz: 0.094),
            (y: 1.02, rx: 0.142 * w, rz: 0.092),
            (y: 1.10, rx: 0.138 * w, rz: 0.090),
            (y: 1.20, rx: 0.148 * w, rz: 0.096),
            (y: 1.30, rx: 0.162 * w, rz: 0.102),
            (y: 1.40, rx: 0.172 * w, rz: 0.104),
            (y: 1.46, rx: 0.168 * w, rz: 0.098),
            (y: 1.50, rx: 0.128 * w, rz: 0.082),
            (y: 1.525, rx: 0.070 * w, rz: 0.060),
        ], color: outfit, bone: chest)
        m.lathe(profile: [
            (y: 0.86, rx: 0.128 * w, rz: 0.088),
            (y: 0.92, rx: 0.140 * w, rz: 0.094),
            (y: 0.98, rx: 0.146 * w, rz: 0.096),
            (y: 1.03, rx: 0.140 * w, rz: 0.092),
        ], color: pants, bone: hips)

        if o.outfit == .suit {
            // Shirt V, tie, pocket square, buttons
            // (v0.94.7): the shirt is a V panel hugging
            // the chest curve — the old flat slab read
            // as two white stripes with the tie lost
            // between them. The tie is wider and a
            // contrasting color (burgundy, or navy on
            // a burgundy suit), with a real knot.
            // Navy tie (v0.94.10): the Founder photo
            // wears navy on navy; the burgundy block
            // read as a red rectangle in Glenn's shot.
            let tie = AvatarSwatch(name: "Tie", r: 0.07,
                                   g: 0.13, b: 0.34)
            m.frontStrip(rows: [
                (y: 1.505, halfWidth: 0.046,
                 edgeZ: 0.076, centerZ: 0.084),
                (y: 1.42, halfWidth: 0.032,
                 edgeZ: 0.104, centerZ: 0.108),
                (y: 1.32, halfWidth: 0.040,
                 edgeZ: 0.104, centerZ: 0.106),
                (y: 1.22, halfWidth: 0.018,
                 edgeZ: 0.100, centerZ: 0.101),
                (y: 1.16, halfWidth: 0,
                 edgeZ: 0.098, centerZ: 0.098),
            ], color: white, bone: chest)
            m.frontStrip(rows: [
                (y: 1.46, halfWidth: 0.015,
                 edgeZ: 0.110, centerZ: 0.112),
                (y: 1.36, halfWidth: 0.018,
                 edgeZ: 0.112, centerZ: 0.114),
                (y: 1.26, halfWidth: 0.021,
                 edgeZ: 0.107, centerZ: 0.109),
                (y: 1.19, halfWidth: 0.020,
                 edgeZ: 0.104, centerZ: 0.106),
                (y: 1.15, halfWidth: 0,
                 edgeZ: 0.102, centerZ: 0.102),
            ], color: tie, bone: chest)
            // Tie knot at the collar.
            m.box(center: Vec3(x: 0, y: 1.485, z: 0.092),
                  size: Vec3(x: 0.042, y: 0.050, z: 0.025),
                  color: tie, bone: chest)
            // Pocket square seated ON the chest
            // surface (z 0.088 at x 0.092 is the
            // lathe surface there), not floating.
            m.box(center: Vec3(x: 0.092 * w, y: 1.375, z: 0.088),
                  size: Vec3(x: 0.045, y: 0.030, z: 0.012),
                  color: white, bone: chest)
            for y in [1.12, 1.04] {
                m.ellipsoid(center: Vec3(x: 0, y: y, z: 0.092),
                            radii: Vec3(x: 0.011, y: 0.011, z: 0.006),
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
            m.frontStrip(rows: [
                (y: 1.48, halfWidth: 0.070 * w,
                 edgeZ: 0.090, centerZ: 0.098),
                (y: 1.38, halfWidth: 0.080 * w,
                 edgeZ: 0.096, centerZ: 0.107),
                (y: 1.26, halfWidth: 0.078 * w,
                 edgeZ: 0.094, centerZ: 0.103),
                (y: 1.14, halfWidth: 0.070 * w,
                 edgeZ: 0.090, centerZ: 0.096),
                (y: 1.04, halfWidth: 0.068 * w,
                 edgeZ: 0.089, centerZ: 0.095),
            ], color: tee, bone: chest)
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
            // Arms (v0.94.7): slimmer segments tucked
            // closer, and the forearm bends FORWARD
            // (+z) in bind geometry. The stage lowers
            // the upper arm by rotating about z, which
            // leaves +z untouched — so the bend
            // survives as a natural elbow instead of
            // the stiff angled hang in the field shot.
            // Bind bones stay T-pose; only the flesh
            // shapes change.
            m.ellipsoid(center: Vec3(x: side * 0.185 * w, y: 1.44, z: 0),
                        radii: Vec3(x: 0.060 * w, y: 0.062, z: 0.066),
                        color: outfit, bone: upper)
            m.cylinder(from: Vec3(x: side * 0.22, y: 1.46, z: 0),
                       to: Vec3(x: side * 0.50, y: 1.46, z: 0),
                       radius: 0.054 * w, color: outfit,
                       bone: upper, radiusEnd: 0.044 * w)
            m.ellipsoid(center: Vec3(x: side * 0.50, y: 1.46, z: 0),
                        radii: Vec3(x: 0.042, y: 0.042, z: 0.042),
                        color: o.outfit == .suit ? outfit : skin,
                        bone: lower)
            m.cylinder(from: Vec3(x: side * 0.50, y: 1.46, z: 0),
                       to: Vec3(x: side * 0.74, y: 1.46, z: 0.085),
                       radius: 0.044 * w,
                       color: o.outfit == .suit ? outfit : skin,
                       bone: lower, radiusEnd: 0.034 * w)
            if o.outfit == .suit {
                // Shirt cuff at the wrist.
                m.cylinder(from: Vec3(x: side * 0.695, y: 1.46, z: 0.069),
                           to: Vec3(x: side * 0.74, y: 1.46, z: 0.085),
                           radius: 0.040 * w, color: white,
                           bone: lower)
            }
            // Hand (v0.94.7): skin-tone, tapered —
            // palm, narrower fingers, a thumb hint —
            // instead of one flat paddle.
            m.ellipsoid(center: Vec3(x: side * 0.795, y: 1.455, z: 0.105),
                        radii: Vec3(x: 0.058, y: 0.020, z: 0.038),
                        color: skin, bone: hand)
            m.ellipsoid(center: Vec3(x: side * 0.852, y: 1.455, z: 0.115),
                        radii: Vec3(x: 0.032, y: 0.016, z: 0.032),
                        color: skin, bone: hand)
            m.ellipsoid(center: Vec3(x: side * 0.775, y: 1.440, z: 0.145),
                        radii: Vec3(x: 0.030, y: 0.014, z: 0.016),
                        color: skin, bone: hand)
            m.cylinder(from: Vec3(x: side * 0.10, y: 0.94, z: 0),
                       to: Vec3(x: side * 0.10, y: 0.50, z: 0),
                       radius: 0.078 * w, color: pants,
                       bone: thigh, radiusEnd: 0.058 * w)
            m.cylinder(from: Vec3(x: side * 0.10, y: 0.50, z: 0),
                       to: Vec3(x: side * 0.10, y: 0.10, z: 0),
                       radius: 0.056 * w, color: pants,
                       bone: shin, radiusEnd: 0.040 * w)
            // Sneaker (v0.94.7): white sole strip,
            // upper, rounded toe box, heel, laces —
            // not a grey blob. The sole is always
            // light, the way sneakers read.
            let sole = AvatarSwatch(name: "Sole",
                                    r: 0.92, g: 0.92, b: 0.90)
            m.box(center: Vec3(x: side * 0.10, y: 0.018, z: 0.055),
                  size: Vec3(x: 0.105, y: 0.036, z: 0.27),
                  color: sole, bone: foot)
            m.box(center: Vec3(x: side * 0.10, y: 0.062, z: 0.045),
                  size: Vec3(x: 0.098, y: 0.055, z: 0.24),
                  color: shoes, bone: foot)
            m.ellipsoid(center: Vec3(x: side * 0.10, y: 0.055, z: 0.155),
                        radii: Vec3(x: 0.050, y: 0.038, z: 0.055),
                        color: shoes, bone: foot)
            m.ellipsoid(center: Vec3(x: side * 0.10, y: 0.065, z: -0.065),
                        radii: Vec3(x: 0.048, y: 0.045, z: 0.035),
                        color: shoes, bone: foot)
            for laceZ in [0.06, 0.09, 0.12] {
                m.box(center: Vec3(x: side * 0.10, y: 0.092, z: laceZ),
                      size: Vec3(x: 0.055, y: 0.008, z: 0.018),
                      color: white, bone: foot)
            }
        }

        return assemble(mesh: m, lenses: lenses,
                        face: face, leftFace: leftFace,
                        rightFace: rightFace, options: o, vrm: vrm)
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
                let corner = abs(p.x - center.x) / 0.026
                return Vec3(x: (p.x - center.x) * 0.35,
                            y: 0.012 * corner, z: 0.002)
            case ("aa", .photoMouth):
                return Vec3(x: 0,
                            y: p.y < center.y ? -0.010 : 0.002,
                            z: 0.002)
            case ("ih", .photoMouth), ("ee", .photoMouth):
                return Vec3(x: (p.x - center.x) * 0.25,
                            y: 0, z: 0)
            case ("ou", .photoMouth), ("oh", .photoMouth):
                return Vec3(x: (p.x - center.x) * -0.20,
                            y: p.y < center.y ? -0.006 : 0,
                            z: 0.006)
            case ("happy", .photoMouth):
                return Vec3(x: (p.x - center.x) * 0.15,
                            y: 0.004, z: 0)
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
                                 face: MeshBuilder,
                                 leftFace: MeshBuilder,
                                 rightFace: MeshBuilder,
                                 options o: AvatarCreatorOptions,
                                 vrm: Bool)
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
        func vec2Accessor(_ values: [(Double, Double)])
            -> Int {
            var flat: [Float] = []
            flat.reserveCapacity(values.count * 2)
            for v in values {
                flat.append(contentsOf: [Float(v.0),
                                         Float(v.1)])
            }
            accessors.append([
                "bufferView": addView(floatData(flat)),
                "componentType": 5126,
                "count": values.count, "type": "VEC2",
            ])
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
                    "TEXCOORD_0": vec2Accessor(m.uvs),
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
        // Photo patches (front/left/right, v0.94.6):
        // material 2+i, texture i, in that order.
        let photoParts: [(MeshBuilder, Data?)] = [
            (face, o.facePhotoJPEG),
            (leftFace, o.leftPhotoJPEG),
            (rightFace, o.rightPhotoJPEG),
        ]
        var photoPrimitives: [[String: Any]] = []
        var photoImageViews: [(Int, Data)] = []
        for (part, data) in photoParts {
            guard !part.positions.isEmpty,
                  let data else { continue }
            photoPrimitives.append(meshPrimitive(
                part, material: 2 + photoPrimitives.count,
                withMorphs: true))
            photoImageViews.append((addView(data), data))
        }
        let hasFace = !photoPrimitives.isEmpty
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
        var photoNodes: [Int] = []
        for i in photoPrimitives.indices {
            photoNodes.append(nodes.count)
            nodes.append([
                "name": "FacePhoto\(i)",
                "mesh": 1 + (hasLenses ? 1 : 0) + i,
                "skin": 0,
            ])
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
        for (i, primitive) in
            photoPrimitives.enumerated() {
            meshes.append([
                "name": "FacePhoto\(i)",
                "primitives": [primitive],
                "extras": ["targetNames": expressionNames],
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
                ]] + photoNodes.map { node in
                    ["node": node, "index": index,
                     "weight": 1.0] as [String: Any]
                },
                "isBinary": false,
                "overrideBlink": "none",
                "overrideLookAt": "none",
                "overrideMouth": "none",
            ]
        }

        var gltf: [String: Any] = [
            "asset": [
                "version": "2.0",
                "generator": "GUS Avatar Creator (StarTek)",
                // v0.94.7: the chosen greeting move
                // travels inside the file.
                "extras": ["gusAction": o.action.rawValue],
            ],
            "extensionsUsed": vrm ? ["VRMC_vrm"] : [],
            "extensions": vrm ? [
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
            ] : [:],
            "scene": 0,
            "scenes": [[
                "name": "Scene",
                "nodes": [0, bodyNode]
                    + (hasLenses ? [lensNode] : [])
                    + photoNodes,
            ]],
            "nodes": nodes,
            "meshes": meshes,
            "materials": [
                [
                    "name": "Avatar",
                    "doubleSided": true,
                    "pbrMetallicRoughness": [
                        "baseColorFactor": [1, 1, 1, 1],
                        "roughnessFactor": 0.62,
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
            ] + photoPrimitives.indices.map { i in
                [
                    "name": "FacePhoto\(i)",
                    "doubleSided": true,
                    // Feathered alpha edge (v0.94.6)
                    // blends the photo into skin tone.
                    "alphaMode": "BLEND",
                    "pbrMetallicRoughness": [
                        "baseColorFactor": [1, 1, 1, 1],
                        "baseColorTexture": ["index": i],
                        "roughnessFactor": 0.65,
                        "metallicFactor": 0,
                    ],
                ] as [String: Any]
            },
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

        if hasFace {
            gltf["images"] = photoImageViews.map {
                view, data in
                [
                    "mimeType": data.prefix(4)
                        == Data([0x89, 0x50, 0x4E, 0x47])
                        ? "image/png" : "image/jpeg",
                    "bufferView": view,
                ] as [String: Any]
            }
            gltf["textures"] =
                photoImageViews.indices.map { i in
                    ["source": i, "sampler": 0]
                }
            gltf["samplers"] = [[
                "magFilter": 9729, "minFilter": 9729,
                "wrapS": 33071, "wrapT": 33071,
            ]]
        }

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

// MARK: - Describe it (v0.94.1)

/// "Describe what you want" (Glenn 2026-12-18: the
/// Mac could type, the iPhone creator could not).
/// Plain keyword reading on this iPhone — no cloud,
/// no model call: hair, glasses, facial hair, outfit,
/// colors, skin-tone words, and build words set the
/// same controls the sliders set, and the words that
/// landed are named back so nothing changes silently.
enum AvatarDescribeParser {
    static func apply(_ text: String,
                      to options: inout AvatarCreatorOptions)
        -> [String] {
        let words = " " + text.lowercased() + " "
        var applied: [String] = []
        func has(_ needles: [String]) -> Bool {
            needles.contains { words.contains($0) }
        }
        if has([" bald", "no hair", "shaved head"]) {
            options.hairStyle = .bald
            applied.append("bald")
        } else if has(["long hair", "long-haired"]) {
            options.hairStyle = .long
            applied.append("long hair")
        } else if has(["short hair", "buzz", "crew cut",
                       " hair"]) {
            options.hairStyle = .short
            applied.append("short hair")
        }
        if has(["glasses", "spectacles", "eyeglasses"]) {
            options.glasses = true
            applied.append("glasses")
        } else if has(["no glasses"]) {
            options.glasses = false
            applied.append("no glasses")
        }
        if has(["stubble"]) {
            options.facialHair = .stubble
            applied.append("stubble")
        } else if has(["beard", "bearded"]) {
            options.facialHair = .beard
            applied.append("beard")
        } else if has(["clean shaven", "clean-shaven",
                       "no beard"]) {
            options.facialHair = .none
            applied.append("clean shaven")
        }
        if has(["suit", "tie", "blazer", "executive",
                "business"]) {
            options.outfit = .suit
            applied.append("suit")
        } else if has(["casual", "t-shirt", "tee ",
                       "hoodie", "jeans"]) {
            options.outfit = .casual
            applied.append("casual outfit")
        }
        // Colors: outfit first, shoes when the word
        // sits near shoe/sneaker, hair when near hair.
        let colorWords: [(String, Int, Int)] = [
            // word, outfit index, shoe index (-1 none)
            ("navy", 0, 3), ("charcoal", 1, -1),
            ("black", 2, 1), ("burgundy", 3, -1),
            ("teal", 4, -1), ("olive", 5, -1),
            ("cream", 6, -1), ("champagne", 7, -1),
            ("gold", 7, -1), ("white", -1, 0),
            ("brown", -1, 2), ("red", -1, 4),
        ]
        for (word, outfitIndex, shoeIndex) in colorWords
        where words.contains(word) {
            if words.contains(word + " shoe")
                || words.contains(word + " sneaker") {
                if shoeIndex >= 0 {
                    options.shoeColorIndex = shoeIndex
                    applied.append("\(word) shoes")
                }
            } else if outfitIndex >= 0 {
                options.outfitColorIndex = outfitIndex
                applied.append("\(word) outfit")
            }
        }
        if has(["sneaker", "trainers"]) {
            if !applied.contains(where: {
                $0.hasSuffix("shoes")
            }) {
                options.shoeColorIndex = 0
                applied.append("white sneakers")
            }
        }
        let hairWords: [(String, Int)] = [
            ("blond", 2), ("blonde", 2), ("red hair", 3),
            ("gray hair", 4), ("grey hair", 4),
            ("silver hair", 5), ("brown hair", 1),
            ("black hair", 0),
        ]
        for (word, index) in hairWords
        where words.contains(word) {
            options.hairColorIndex = index
            applied.append(word)
        }
        let skinWords: [(String, Int)] = [
            ("fair skin", 0), ("pale", 0),
            ("light skin", 1), ("medium skin", 2),
            ("tan skin", 3), ("tanned", 3),
            ("deep skin", 4), ("dark skin", 5),
            ("rich skin", 5),
        ]
        for (word, index) in skinWords
        where words.contains(word) {
            options.skinIndex = index
            applied.append(word)
        }
        if has(["slim", "thin", "lean", "skinny"]) {
            options.build = 0.85
            applied.append("slim build")
        } else if has(["broad", "muscular", "stocky",
                       "big build", "athletic"]) {
            options.build = 1.18
            applied.append("broad build")
        }
        if has(["tall"]) {
            options.height = 1.06
            applied.append("taller")
        } else if has(["short "]) {
            options.height = 0.95
            applied.append("shorter")
        }
        if has(["woman", "female", "lady", "girl"]) {
            if options.hairStyle == .bald {
                options.hairStyle = .long
            }
            options.build = min(options.build, 0.9)
            applied.append("female preset shape")
        }
        return applied
    }
}
