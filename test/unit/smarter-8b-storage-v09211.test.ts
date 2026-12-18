/**
 * v0.92.11: the 8B seeing brains take the Basics slots
 * and Downloaded brains becomes a storage manager.
 * v0.93.0 streamline: the 8B pair moves to Advanced as
 * the "bigger (8B)" options (same stable ids/pins) and
 * the 4B pair takes the Basics slots — assertions below
 * track the current lineup, history stays in git.
 *
 * Smarter vision = Qwen3-VL-8B-Instruct at IQ3_M +
 * Q8_0 projector (mradermacher i1 GGUF); Smarter
 * uncensored vision = huihui-ai's abliterated twin at
 * the same quant. IQ3_M (lower precision) is what fits
 * an 8B pair under the 40%-of-RAM BrainFit cap on a
 * 12 GB phone; smaller phones get the plain too-big
 * refusal, same class as Smartest. The 4B uncensored
 * pair demotes to Advanced under a plainer name, same
 * stable id — downloads/assignments never break. The
 * Mac keeps its 7B Smarter vision through Ollama
 * (honest per-platform small print). Pins verified
 * against Hugging Face 2026-12-14; on-device load is
 * the field gate, not claimed here.
 *
 * Downloaded brains (BrainManagerView): total space,
 * each brain's size, Size/Name sort (largest first),
 * Delete per brain except Everyday, confirmation
 * naming the space freed, not-downloaded below.
 *
 * Watch avatar centered on both axes (Glenn's field
 * report): framed fill + clip on the wrist, centered
 * aspect-fill crop at capture on the phone.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const swift = read("apps/ios/Shared/ModelManifest.swift");
const manifest = JSON.parse(read("apps/ios/Models/manifest.json"));
const brains = read("apps/ios/App/BrainViews.swift");
const manager = read("apps/ios/App/BrainManagerView.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const downloader = read("apps/ios/Shared/ModelDownloader.swift");
const watch = read("apps/ios/Watch/WatchCommunicatorView.swift");
const avatarStore = read("apps/ios/App/CustomAvatarStore.swift");
const help = read("packages/panel/src/help.ts");
const localModels = read("packages/control-plane/src/local-models.ts");

const SMARTER = {
  id: "brain-qwen3-vl-8b-instruct-iq3m",
  bytes: 3896621984,
  sha: "c44e15b3bd896afe54f8e61d6269da39ac2767c5896c8fc1b1cd7cde47f70c3c",
  projBytes: 752289824,
  projSha: "7e848608a42de7e514803662b922f3835ce4191cde2709af1a2882d682c67718",
  total: 4648911808,
};
const UNCENSORED = {
  id: "brain-qwen3-vl-8b-instruct-abliterated-iq3m",
  bytes: 3896622368,
  sha: "393db40086e0b3b5802586c9bf93c92500590bbd1c58d387674c8be8dd532891",
  projBytes: 752290176,
  projSha: "8083b2ccf0351ce673fca1dd5667ad1fd49861c72dccebb16f3dd32aa6c42fb6",
  total: 4648912544,
};

for (const [label, pin] of [["Smarter vision — bigger (8B)", SMARTER], ["Smarter uncensored vision — bigger (8B)", UNCENSORED]] as const) {
  test(`manifest: ${label} exact HF pins, pair, BrainFit`, () => {
    const e = manifest.downloads.find((d: { id: string }) => d.id === pin.id);
    assert.ok(e, "entry in manifest.json");
    assert.equal(e.plainName, label);
    assert.equal(e.bytes, pin.bytes);
    assert.equal(e.sha256, pin.sha);
    assert.equal(e.projector.bytes, pin.projBytes);
    assert.equal(e.projector.sha256, pin.projSha);
    assert.ok(e.url.startsWith("https://huggingface.co/mradermacher/"));
    assert.ok(e.projector.url.startsWith("https://huggingface.co/mradermacher/"));
    assert.ok(e.license.includes("Apache-2.0"));
    assert.equal(e.bytes + e.projector.bytes, pin.total);
    // BrainFit: under the 40%-of-RAM cap on a 12 GB
    // phone (4.8 GB), over it on an 8 GB phone — the
    // gate refuses there in plain words, like Smartest.
    assert.ok(pin.total < 0.4 * 12_000_000_000, "fits BrainFit cap on a 12 GB phone");
    assert.ok(pin.total > 0.4 * 8_000_000_000, "honestly too big for an 8 GB phone");
    // Swift embeds the same pins.
    const grouped = (n: number) => n.toString().replace(/\B(?=(\d{3})+(?!\d))/g, "_");
    assert.ok(swift.includes(grouped(pin.bytes)) && swift.includes(pin.sha));
    assert.ok(swift.includes(grouped(pin.projBytes)) && swift.includes(pin.projSha));
    assert.ok(swift.includes(e.url) && swift.includes(e.projector.url));
    assert.ok(swift.includes(e.fileName) && swift.includes(e.projector.fileName));
    // Plain copy: lower precision to fit, thinks
    // harder, slower, warmer — said, not hidden.
    assert.ok(e.plainDescription.includes("Squeezed to fit") && e.plainDescription.includes("slower, warmer"));
    assert.ok(e.plainDescription.includes("Not recommended"),
      "v0.93.0: the bigger 8B carries the not-recommended warning");
    assert.ok(e.modelLabel.includes("IQ3_M"));
  });
}

test("lineup: 4B pair in Basics, 8B pair Advanced bigger by stable id (v0.93.0)", () => {
  assert.ok(swift.includes(
    "basicsEntries: [ModelDownloadEntry] = [brainVision, brainSmarterVision, brainUncensoredVision, brainSmarter]"));
  assert.ok(swift.includes(
    "advancedEntries: [ModelDownloadEntry] = [brainVisionLegacy, brainSmarterVisionBigger, brainSmarterUncensoredVisionBigger, brainSmarterBigger, brainMostOpenSmarter, brainMedGemma, brain, brainAggressive, brainAbliterated]"));
  assert.ok(swift.includes('id: "brain-qwen3-vl-4b-instruct-q4km"'),
    "Smarter vision Basics is the 4B pair");
  assert.ok(swift.includes('id: "brain-qwen3-vl-4b-instruct-abliterated-q4km"'),
    "4B downloads/assignments keep resolving");
  assert.ok(swift.includes('id: "brain-qwen3-vl-8b-instruct-iq3m"')
    && swift.includes('id: "brain-qwen3-vl-8b-instruct-abliterated-iq3m"'),
    "8B downloads/assignments keep resolving under Advanced");
  assert.ok(swift.includes('plainName: "Smarter vision — bigger (8B)"'));
  assert.ok(swift.includes('plainName: "Smarter uncensored vision — bigger (8B)"'));
  assert.ok(!swift.includes('plainName: "Uncensored vision — smaller, faster"'),
    "the v0.92.11 demoted-4B name is gone; the 4B is Basics again");
  assert.ok(!swift.includes("SmarterVisionCard") && !settings.includes("SmarterVisionCard()"),
    "the not-offered 7B card is gone from the iPhone");
  assert.ok(settings.includes("BrainRowView(entry: GUSModelManifest.brainSmarterVision)"));
  assert.ok(settings.includes("BrainRowView(entry: GUSModelManifest.brainUncensoredVision)"));
  assert.ok(picker.includes("brainMenuItem(GUSModelManifest.brainSmarterVision"),
    "Smarter vision is pickable per persona now");
  assert.ok(picker.includes("brainMenuItem(GUSModelManifest.brainUncensoredVision"));
  // Mac keeps the 7B behind the same plain name.
  assert.ok(localModels.includes('ollamaTag: "qwen2.5vl:7b"'));
  assert.equal(manifest.lineup.smarterVision.pinsVerified, false,
    "7B pins still honestly unverified, no fake download");
});

test("storage manager: Downloaded brains, total, sort, delete rules", () => {
  assert.ok(manager.includes('Text("Downloaded brains")'));
  assert.ok(manager.includes("library.downloadedSizeText"),
    "total space used");
  assert.ok(manager.includes('case size = "Size"') && manager.includes('case name = "Name"'),
    "Size/Name sort toggle");
  assert.ok(manager.includes("$0.totalBytes > $1.totalBytes"),
    "size sort is largest first");
  assert.ok(manager.includes('Text("Not downloaded")'),
    "not-downloaded listed separately below");
  assert.ok(manager.indexOf('Text("Downloaded brains")')
    < manager.indexOf('Text("Not downloaded")'));
  // Delete: confirmation names the space freed;
  // Everyday has no Delete and the library refuses.
  assert.ok(brains.includes("confirmationDialog"));
  assert.ok(brains.includes("Delete — frees \\(entry.sizeText)"));
  assert.ok(brains.includes("This frees \\(entry.sizeText) on this iPhone."));
  assert.ok(brains.includes("entry.id != GUSModelManifest.brainVision.id"));
  assert.ok(downloader.includes(
    "guard entry.id != GUSModelManifest.brainVision.id else { return }"));
  assert.ok(help.includes("Downloaded brains lists every brain on the iPhone"));
});

test("watch avatar: centered both axes, portraits too, no stretch at capture", () => {
  assert.ok(watch.includes(".frame(width: geo.size.width, height: geo.size.height)"));
  assert.ok(watch.includes(".clipped()"));
  assert.ok(watch.includes("anchor: .center"), "pulse scales from center");
  assert.ok(!watch.slice(watch.indexOf("private var avatar"), watch.indexOf("private var buttons")).includes("anchor: .bottom"));
  // Both the imported still and persona portraits ride
  // the same framed fill.
  assert.ok(watch.includes("Image(uiImage: image)"));
  assert.ok(watch.includes("Image(persona.faceImageName)"));
  assert.equal((watch.match(/aspectRatio\(contentMode: \.fill\)/g) ?? []).length, 4); // + board Img mode center/full-screen (v0.92.12)
  // Phone capture: centered aspect-fill crop, not a stretch.
  assert.ok(avatarStore.includes("(side - drawn.width) / 2"));
  assert.ok(avatarStore.includes("(side - drawn.height) / 2"));
  assert.ok(!avatarStore.includes("image.draw(in: CGRect(x: 0, y: 0, width: side, height: side))"));
});

test("watch display board: tap text for full screen, tap again returns", () => {
  const board = watch.slice(watch.indexOf("struct WatchDisplayBoardView"));
  assert.ok(board.includes("@State private var fullScreen = false"));
  assert.ok(board.includes("boardSingleTap { fullScreen = true }"),
    "tap the big text (any mode: it renders boardText)");
  assert.ok(board.includes("boardSingleTap { fullScreen = false }"),
    "tap again brings the controls back");
  const full = board.slice(board.indexOf("if fullScreen {"), board.indexOf("private var board"));
  assert.ok(full.includes("Text(boardText)"));
  assert.ok(!full.includes("Mode.allCases") && !full.includes('Button("Edit")'),
    "full screen is text only — no pills, no Edit");
});

test("watch icon: 41/45/49mm home sizes present, icon named, build gate loud", () => {
  const contents = JSON.parse(read(
    "apps/ios/Watch/Assets.xcassets/AppIcon.appiconset/Contents.json"));
  for (const pt of [46, 51, 54]) {
    const entry = contents.images.find(
      (i: { size: string }) => i.size === `${pt}x${pt}`);
    assert.ok(entry, `${pt}x${pt} home-screen entry (missing sizes = placeholder)`);
    const b64 = read(`apps/ios/WatchIconMasters/${entry.filename}.b64`);
    const png = Buffer.from(b64, "base64");
    assert.equal(png.readUInt32BE(16), pt * 2, `${entry.filename} width`);
    assert.equal(png.readUInt32BE(20), pt * 2, `${entry.filename} height`);
    assert.equal(png[25], 2, "opaque RGB, no alpha");
  }
  const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(
    (pbxproj.match(/INFOPLIST_KEY_CFBundleIconName = AppIcon;/g) ?? []).length, 2,
    "Watch generated plist names the icon, Debug+Release");
  assert.equal(
    (pbxproj.match(/ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;/g) ?? []).length, 2);
  const buildIpa = read("hosts/ios-app/build-ipa.sh");
  assert.ok(buildIpa.includes("Watch/GUSWatch.app"));
  assert.ok(buildIpa.includes("CFBundleIconName"),
    "build refuses to ship a placeholder watch icon");
});

test("version 0.94.0 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.94\.0"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.94\.0/);
  assert.equal((read("site-facts.json").match(/0\.94\.0/g) ?? []).length, 2);
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.94\.0/g) ?? []).length, 8);
});
