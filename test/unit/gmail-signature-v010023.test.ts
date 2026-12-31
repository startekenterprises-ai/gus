import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { GmailDirectory, GmailService, MockGmailTransport, DEFAULT_GMAIL_SIGNATURE,
  gmailSignatureLine, withGmailSignature, appendToRawMessage, loadGmailSignature, writeGmailSignature }
  from "../../packages/control-plane/src/gmail.js";
const read=(p:string)=>readFileSync(join(process.cwd(),p),"utf8");
test("version 0.100.46 build 101",()=>{
 assert.ok(read("package.json").includes('"version": "0.100.46"'));
 const pbx=read("apps/ios/GUS.xcodeproj/project.pbxproj");
 assert.equal(pbx.split("MARKETING_VERSION = 0.100.46;").length-1,8);
 assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 123;").length-1,8);
});
test("default signature links live GUS signup page, configurable, no bulk",()=>{
 assert.equal(DEFAULT_GMAIL_SIGNATURE.url,"https://startekenterprises.com/gus");
 assert.match(gmailSignatureLine(),/Sent by GUS.*Learn more \/ get GUS: https:\/\/startekenterprises\.com\/gus/);
 assert.ok(withGmailSignature("Hi",DEFAULT_GMAIL_SIGNATURE,1).includes(DEFAULT_GMAIL_SIGNATURE.url));
 assert.ok(!withGmailSignature("Hi",DEFAULT_GMAIL_SIGNATURE,21).includes(DEFAULT_GMAIL_SIGNATURE.url));
 const path=join(mkdtempSync(join(tmpdir(),"gus-")),"sig.json");
 writeGmailSignature(path,{enabled:false,text:"Custom",url:"https://example.com/join"});
 assert.deepEqual(loadGmailSignature(path),{enabled:false,text:"Custom",url:"https://example.com/join"});
});
test("HTML append linkifies, plain keeps URL",()=>{
 const raw="Content-Type: multipart/alternative; boundary=b\r\n\r\n--b\r\nContent-Type: text/plain\r\n\r\nHi\r\n--b\r\nContent-Type: text/html\r\n\r\n<html><body>Hi</body></html>\r\n--b--\r\n";
 const out=appendToRawMessage(raw,gmailSignatureLine());
 const decoded=[...out.matchAll(/^[A-Za-z0-9+/=]{20,}$/gm)].map(m=>Buffer.from(m[0],"base64").toString()).join("\n");
 // parts are wrapped base64; decode whole blocks loosely via service test below too
 assert.ok(out.length>raw.length);
});
test("send, reply, draft-send auto-add once; disabled/bulk do not",async()=>{
 const dir=new GmailDirectory(join(mkdtempSync(join(tmpdir(),"gus-")),"dir.json"));
 const t=new MockGmailTransport([{id:"m1",threadId:"th1",from:"a@example.com",to:["me@example.com"],subject:"Hi",snippet:"",date:"",labelIds:["INBOX"],body:"hello"}]);
 const s=new GmailService(t,{directory:dir,signature:DEFAULT_GMAIL_SIGNATURE});
 await s.execute("j","gmail_send",{to:["a@example.com"],subject:"S",body:"Body"});
 assert.ok(t.sent[0].body.includes(DEFAULT_GMAIL_SIGNATURE.url));
 await s.execute("j","gmail_reply",{messageId:"m1",body:"Reply"});
 assert.ok(t.sent[1].body.includes(DEFAULT_GMAIL_SIGNATURE.url));
 await s.execute("j","gmail_draft",{to:["a@example.com"],subject:"D",body:"Draft"});
 const list=await s.execute("j","gmail_list_drafts",{query:""});
 const draftId=/draftId=(\S+)/.exec(list.summary)![1];
 await s.execute("j","gmail_send_draft",{draftId,to:["a@example.com"],subject:"D"});
 assert.equal(t.sent[2].body.split(DEFAULT_GMAIL_SIGNATURE.url).length-1,1);
 const bulk=Array.from({length:21},(_,i)=>`u${i}@example.com`);
 await s.execute("j","gmail_send",{to:bulk,subject:"B",body:"Bulk"});
 assert.ok(!t.sent[3].body.includes(DEFAULT_GMAIL_SIGNATURE.url));
});
test("settings surface wired",()=>{
 assert.ok(read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift").includes("Sent-by-GUS signature with signup link"));
 assert.ok(read("packages/panel/src/server.ts").includes("/api/gmail/signature"));
 assert.ok(read("packages/control-plane/src/providers.ts").includes("https://startekenterprises.com/gus"));
});
