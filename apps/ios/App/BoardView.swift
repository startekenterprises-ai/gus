import SwiftUI
import WebKit

/// Endeavor board + intake portal (v0.100.4) — additive and
/// toggle-gated (Settings → Board & intake, `gus.board.enabled`,
/// Board is a proper navigation destination: the glance is
/// home, Full board / Intake PUSH full-screen inside this
/// tab and stay until explicit Back (Glenn field feedback:
/// the old Done-sheet popups vanished).
/// default ON so Glenn sees it; flip it off and the tab is gone
/// and GUS is exactly v0.99.1). Call/chat/brains never import
/// this file.
///
/// Auth: a PER-USER Portal token the operator pastes here,
/// held in this iPhone's Keychain (`gus.board.token`) — never
/// baked into the app, never shown back, never logged.
/// Google cloud identity (v0.100.40 prep) shows its
/// role/tenant here and its JWT is ready for board, but the
/// Portal does not accept that JWT server-side yet — board
/// data still rides the pasted token, and the UI says so.
/// No token = connect state only, no board data. Tenant
/// isolation is server-side: the
/// app sends no tenant id and shows only rows the server
/// scopes to this credential.
///
/// Writes (claim/release/post/add blocker) go through the
/// Portal API, which Shield-scans and audit-logs them; the
/// server receipt id is shown after each write.
///
/// Phone is a MOBILE view (v0.100.13, Glenn): vertical
/// highlight cards tap-to-filter, row tap opens a detail
/// sheet, and Claim/Release live ONLY inside that detail
/// behind a confirmation naming the row — too powerful to
/// fire from the list without seeing details. Full
/// functionality is one prominent tap away in Safari;
/// the embedded page defaults to a mobile user agent so
/// the Portal serves its mobile layout, with a persisted
/// Desktop site toggle. Mac keeps the full embedded board.
enum BoardSettings {
    static var token: String {
        get { Keychain.read("gus.board.token") ?? "" }
        set { Keychain.write("gus.board.token", newValue) }
    }
    static var portalURL: String {
        get { UserDefaults.standard.string(forKey: "gus.board.portalURL")
            ?? "https://portal.startekenterprises.com" }
        set { UserDefaults.standard.set(newValue, forKey: "gus.board.portalURL") }
    }
    static var intakeURL: String {
        get { UserDefaults.standard.string(forKey: "gus.board.intakeURL")
            ?? "https://port-concept.startekenterprises.com" }
        set { UserDefaults.standard.set(newValue, forKey: "gus.board.intakeURL") }
    }
    static var isConnected: Bool { !token.trimmingCharacters(in: .whitespaces).isEmpty }
}


/// Excel-like board display options (v0.100.13, Glenn:
/// row 1 notes made the row overly tall; the horizontal
/// slider hides too fast). A host-gated user script styles
/// ONLY the Portal host — sign-in pages on other hosts
/// (Google/Cloudflare) never see it, and on the Portal it
/// touches presentation only: wrap on/off, row height
/// Compact (2 lines) / Normal (4) / Expanded with a
/// per-cell more/less, an always-visible thick horizontal
/// scrollbar plus fixed ◀ ▶ scroll buttons, and a sticky
/// first column. v0.100.15 (Glenn's Mac shot: columns
/// squished to vertical letters): per-type minimum
/// column widths, table-layout auto at max-content so
/// the board scrolls sideways instead of squishing,
/// Excel drag handles on header edges (double-click
/// auto-fits), Compact/Readable/Wide presets and a
/// reset — dragged widths persist in the web view's
/// localStorage and in Settings. Choices persist in
/// Settings; changing
/// them re-applies live without a reload.
enum BoardDisplay {
    /// Column widths dragged in the page persist twice
    /// (v0.100.15): localStorage in the web view AND this
    /// settings copy (the page posts them over the
    /// gusBoardWidths handler; only a bounded
    /// string-to-number map is accepted and stored).
    static let widthsKey = "gus.board.columnWidths"

    static func savedWidthsJSON() -> String {
        guard let raw = UserDefaults.standard.string(forKey: widthsKey),
              let data = raw.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data))
                as? [String: Any]
        else { return "{}" }
        return cleanWidthsJSON(obj)
    }

    @discardableResult
    static func storeWidths(fromPosted text: String) -> Bool {
        guard let data = text.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data))
                as? [String: Any]
        else { return false }
        UserDefaults.standard.set(cleanWidthsJSON(obj), forKey: widthsKey)
        return true
    }

    private static func cleanWidthsJSON(_ obj: [String: Any]) -> String {
        var clean: [String: Int] = [:]
        for (key, value) in obj {
            if clean.count >= 64 { break }
            guard key.count <= 80,
                  let number = value as? NSNumber
            else { continue }
            let width = Int(number.int64Value)
            if width >= 48 && width <= 900 { clean[key] = width }
        }
        guard let data = try? JSONSerialization.data(
                withJSONObject: clean),
              let text = String(data: data, encoding: .utf8)
        else { return "{}" }
        return text
    }

    static func script(host: String, wrap: Bool, rowHeight: String,
                       scrollbar: Bool, sticky: Bool,
                       columnPreset: String = "readable",
                       columnReset: String = "") -> String {
        let cfg = "{host:'\(host)',wrap:\(wrap),rowHeight:'\(rowHeight)',"
            + "scrollbar:\(scrollbar),sticky:\(sticky),"
            + "columnPreset:'\(columnPreset)',"
            + "columnReset:'\(columnReset)',"
            + "savedWidths:\(savedWidthsJSON())}"
        return "window.__gusBoardCfg=\(cfg);"
            + "if(window.__gusBoardDisplay){window.__gusBoardDisplay(window.__gusBoardCfg);}"
            + body
    }

    static func applyJS(wrap: Bool, rowHeight: String,
                        scrollbar: Bool, sticky: Bool,
                        columnPreset: String = "readable",
                        columnReset: String = "") -> String {
        "window.__gusBoardDisplay&&window.__gusBoardDisplay("
            + "{wrap:\(wrap),rowHeight:'\(rowHeight)',"
            + "scrollbar:\(scrollbar),sticky:\(sticky),"
            + "columnPreset:'\(columnPreset)',"
            + "columnReset:'\(columnReset)'});"
    }

    private static let body = #"""
    (function(){
      if(window.__gusBoardInstalled)return;
      window.__gusBoardInstalled=true;
      var cfg=window.__gusBoardCfg||{};
      var WIDTH_KEY='gus.board.columnWidths.v1';
      var PRESET_KEY='gus.board.columnPreset.v1';
      var RESET_KEY='gus.board.columnReset.v1';
      var manual={};
      var widthsLoaded=false;
      function store(k,v){try{if(v===null)localStorage.removeItem(k);else localStorage.setItem(k,v);}catch(e){}}
      function read(k){try{return localStorage.getItem(k);}catch(e){return null;}}
      function clampWidth(w){w=Math.round(Number(w)||0);return Math.max(48,Math.min(900,w));}
      function cleanWidths(obj){
        var out={},n=0;
        if(!obj||typeof obj!=='object')return out;
        for(var k in obj){
          if(n>=64)break;
          var w=Number(obj[k]);
          if(isFinite(w)&&w>=48&&w<=900&&String(k).length<=80){out[String(k)]=clampWidth(w);n++;}
        }
        return out;
      }
      function loadWidths(){
        if(widthsLoaded)return;
        widthsLoaded=true;
        manual=cleanWidths(cfg.savedWidths||{});
        try{
          var local=cleanWidths(JSON.parse(read(WIDTH_KEY)||'{}'));
          for(var k in local)manual[k]=local[k];
        }catch(e){}
      }
      function persistWidths(){
        var text=JSON.stringify(manual);
        store(WIDTH_KEY,text);
        try{
          if(window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.gusBoardWidths){
            window.webkit.messageHandlers.gusBoardWidths.postMessage(text);
          }
        }catch(e){}
      }
      function resetWidths(){
        manual={};
        store(WIDTH_KEY,null);
        persistWidths();
        columns();
      }
      function lines(){return cfg.rowHeight==='normal'?4:2;}
      function apply(next){
        if(next){for(var k in next)cfg[k]=next[k];}
        if(cfg.host&&location.hostname!==cfg.host)return;
        var h=document.documentElement;if(!h)return;
        loadWidths();
        var preset=cfg.columnPreset||'readable';
        var lastPreset=read(PRESET_KEY);
        if(lastPreset===null){store(PRESET_KEY,preset);}
        else if(lastPreset!==preset){
          store(PRESET_KEY,preset);
          manual={};store(WIDTH_KEY,null);persistWidths();
        }
        var resetToken=String(cfg.columnReset||'');
        var lastReset=read(RESET_KEY);
        if(lastReset===null){store(RESET_KEY,resetToken);}
        else if(resetToken&&lastReset!==resetToken){
          store(RESET_KEY,resetToken);
          manual={};store(WIDTH_KEY,null);persistWidths();
        }
        h.classList.toggle('gus-wrap-on',!!cfg.wrap);
        h.classList.toggle('gus-wrap-off',!cfg.wrap);
        h.classList.toggle('gus-rows-compact',cfg.rowHeight==='compact');
        h.classList.toggle('gus-rows-normal',cfg.rowHeight==='normal');
        h.classList.toggle('gus-rows-expanded',cfg.rowHeight==='expanded');
        h.classList.toggle('gus-scrollbars',!!cfg.scrollbar);
        h.classList.toggle('gus-sticky',!!cfg.sticky);
        h.classList.add('gus-cols');
        style();clamp();columns();buttons();topBar();
      }
      window.__gusBoardDisplay=apply;
      function style(){
        if(document.getElementById('gus-board-style'))return;
        var s=document.createElement('style');s.id='gus-board-style';
        s.textContent=[
        'html.gus-wrap-on td,html.gus-wrap-on th{white-space:normal!important;overflow-wrap:anywhere;word-break:break-word}',
        'html.gus-wrap-off td,html.gus-wrap-off th{white-space:nowrap!important;max-width:none!important;overflow:hidden;text-overflow:ellipsis}',
        'html.gus-wrap-off .gus-clamp{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}',
        '.gus-clamp{display:-webkit-box;-webkit-box-orient:vertical;overflow:hidden}',
        'html.gus-rows-compact .gus-clamp{-webkit-line-clamp:2}',
        'html.gus-rows-normal .gus-clamp{-webkit-line-clamp:4}',
        'html.gus-rows-expanded .gus-clamp,html .gus-clamp.gus-open{-webkit-line-clamp:unset;display:block}',
        '.gus-more{display:block;margin-top:2px;padding:0;border:0;background:none;color:#4da3ff;font:inherit;font-size:11px;cursor:pointer}',
        'html.gus-scrollbars *{scrollbar-width:auto!important}',
        'html.gus-scrollbars *::-webkit-scrollbar{height:14px!important;width:14px!important}',
        'html.gus-scrollbars *::-webkit-scrollbar-thumb{background:rgba(140,140,140,.85);border-radius:7px;border:2px solid transparent;background-clip:padding-box}',
        'html.gus-scrollbars *::-webkit-scrollbar-track{background:rgba(140,140,140,.25)}',
        'html.gus-sticky table th:first-child,html.gus-sticky table td:first-child{position:sticky;left:0;z-index:2;background-color:color-mix(in srgb,Canvas 92%,transparent)}',
        'html.gus-cols body{overflow-x:auto!important}',
        '.gus-scroll-x{overflow-x:auto!important;max-width:100%!important;-webkit-overflow-scrolling:touch}',
        'table.gus-board-table{table-layout:auto!important;width:max-content!important;min-width:100%!important}',
        'table.gus-board-table th,table.gus-board-table td{max-width:none!important}',
        'table.gus-board-table th.gus-col-head{position:relative}',
        'html.gus-sticky table.gus-board-table th.gus-col-head:first-child{position:sticky}',
        '.gus-resize-handle{position:absolute;right:-5px;top:0;width:10px;height:100%;min-height:24px;cursor:col-resize;touch-action:none;z-index:6}',
        '.gus-resize-handle:hover{background:rgba(77,163,255,.45)}',
        'table.gus-measuring td,table.gus-measuring th{white-space:nowrap!important}',
        '#gus-top-bar{position:sticky;top:0;z-index:2147483001;display:flex;align-items:center;gap:10px;padding:6px 12px;background:rgba(20,24,38,.96);color:#fff;font:600 13px system-ui}',
        '#gus-top-bar button{margin-left:auto;width:34px;height:28px;border-radius:8px;border:1px solid rgba(255,255,255,.35);background:transparent;color:#fff;cursor:pointer;font-size:15px}',
        '.gus-top-hidden{display:none!important}',
        '#gus-scroll-btns{position:fixed;right:14px;bottom:54px;z-index:2147483000;display:flex;gap:6px}',
        '#gus-scroll-btns button{width:40px;height:40px;border-radius:20px;border:1px solid rgba(140,140,140,.6);background:rgba(30,30,30,.82);color:#fff;font-size:17px;cursor:pointer}'
        ].join('\n');
        (document.head||document.documentElement).appendChild(s);
      }
      function clamp(){
        if(cfg.rowHeight==='expanded')return;
        var cells=document.querySelectorAll('table td,table th');
        cells.forEach(function(cell){
          if(cell.querySelector('button,input,select,textarea'))return;
          var wrap=cell.querySelector(':scope > .gus-clamp');
          if(!wrap){
            if((cell.textContent||'').trim().length<60)return;
            wrap=document.createElement('div');wrap.className='gus-clamp';
            while(cell.firstChild)wrap.appendChild(cell.firstChild);
            cell.appendChild(wrap);
          }
          var btn=cell.querySelector(':scope > .gus-more');
          var clipped=wrap.scrollHeight>wrap.clientHeight+4;
          if(clipped&&!btn){
            btn=document.createElement('button');btn.className='gus-more';
            btn.type='button';btn.textContent='more';
            btn.addEventListener('click',function(ev){
              ev.preventDefault();ev.stopPropagation();
              var open=wrap.classList.toggle('gus-open');
              btn.textContent=open?'less':'more';
            });
            cell.appendChild(btn);
          }else if(!clipped&&btn&&!wrap.classList.contains('gus-open')){
            btn.remove();
          }
        });
      }
      function headerText(cell){
        var text='';
        cell.childNodes.forEach(function(node){
          if(node.nodeType===3)text+=node.textContent+' ';
          else if(node.nodeType===1&&!node.classList.contains('gus-resize-handle')&&!node.classList.contains('gus-more')){
            text+=(node.textContent||'')+' ';
          }
        });
        return text.replace(/\s+/g,' ').trim().toLowerCase();
      }
      function typeMin(name){
        var base=160;
        if(/(^|\b)(id|#|priority|p1)(\b|$)/.test(name))base=72;
        else if(/status|state|stage/.test(name))base=120;
        else if(/owner|assignee|waiting|assigned/.test(name))base=140;
        else if(/due|date|deadline/.test(name))base=118;
        else if(/revenue|money|amount|cost|price|\$/.test(name))base=140;
        else if(/next|todo|action/.test(name))base=300;
        else if(/note|description|detail|comment|blocker|decision/.test(name))base=360;
        else if(/title|name|endeavor|task|subject/.test(name))base=280;
        var preset=cfg.columnPreset||'readable';
        var factor=preset==='compact'?0.78:(preset==='wide'?1.45:1);
        return Math.round(base*factor);
      }
      function headerCells(table){
        var rows=table.querySelectorAll('tr');
        for(var i=0;i<rows.length;i++){
          var ths=rows[i].querySelectorAll(':scope > th');
          if(ths.length)return Array.prototype.slice.call(ths);
        }
        if(rows.length)return Array.prototype.slice.call(rows[0].children);
        return [];
      }
      function columnKey(cell,index,seen){
        var name=headerText(cell).slice(0,60);
        var key=name||('col'+index);
        if(seen[key])key=key+'#'+index;
        seen[key]=true;
        return key;
      }
      function setColumn(table,index,width){
        var group=table.querySelector(':scope > colgroup.gus-colgroup');
        if(group&&group.children[index]){
          group.children[index].style.width=width+'px';
          group.children[index].style.minWidth=width+'px';
        }
        var heads=headerCells(table);
        if(heads[index]){
          heads[index].style.width=width+'px';
          heads[index].style.minWidth=width+'px';
        }
      }
      function autoFit(table,index,key,name){
        var floor=typeMin(name);
        var best=floor;
        table.classList.add('gus-measuring');
        var rows=table.querySelectorAll('tr');
        var count=Math.min(rows.length,200);
        for(var i=0;i<count;i++){
          var cell=rows[i].children[index];
          if(!cell)continue;
          var w=cell.scrollWidth+24;
          if(w>best)best=w;
        }
        table.classList.remove('gus-measuring');
        best=Math.max(floor,Math.min(560,best));
        manual[key]=best;
        setColumn(table,index,best);
        persistWidths();
      }
      function addHandle(table,cell,index,key,name){
        if(cell.querySelector(':scope > .gus-resize-handle'))return;
        var handle=document.createElement('span');
        handle.className='gus-resize-handle';
        handle.title='Drag to resize column · double-click to auto-fit';
        handle.setAttribute('aria-label','Resize column — drag, or double-click to auto-fit');
        handle.addEventListener('pointerdown',function(ev){
          ev.preventDefault();ev.stopPropagation();
          var startX=ev.clientX;
          var startW=cell.getBoundingClientRect().width;
          function move(e2){
            var w=clampWidth(startW+(e2.clientX-startX));
            manual[key]=w;
            setColumn(table,index,w);
          }
          function up(){
            document.removeEventListener('pointermove',move,true);
            document.removeEventListener('pointerup',up,true);
            persistWidths();
          }
          document.addEventListener('pointermove',move,true);
          document.addEventListener('pointerup',up,true);
        });
        handle.addEventListener('dblclick',function(ev){
          ev.preventDefault();ev.stopPropagation();
          autoFit(table,index,key,name);
        });
        handle.addEventListener('click',function(ev){
          ev.preventDefault();ev.stopPropagation();
        });
        cell.appendChild(handle);
      }
      function columns(){
        document.querySelectorAll('table').forEach(function(table){
          var heads=headerCells(table);
          if(heads.length<2)return;
          table.classList.add('gus-board-table');
          var parent=table.parentElement;
          if(parent&&parent!==document.body)parent.classList.add('gus-scroll-x');
          var group=table.querySelector(':scope > colgroup');
          if(!group){
            group=document.createElement('colgroup');
            table.insertBefore(group,table.firstChild);
          }
          group.classList.add('gus-colgroup');
          while(group.children.length<heads.length){
            group.appendChild(document.createElement('col'));
          }
          var seen={};
          heads.forEach(function(cell,index){
            var name=headerText(cell);
            var key=columnKey(cell,index,seen);
            cell.classList.add('gus-col-head');
            var width=manual[key]||typeMin(name);
            setColumn(table,index,width);
            addHandle(table,cell,index,key,name);
          });
        });
      }
      function topBar(){
        var table=document.querySelector('table');
        if(!table||!document.body)return;
        var bar=document.getElementById('gus-top-bar');
        var collapsed=read('gus.board.topCollapsed')==='1';
        if(!bar){
          bar=document.createElement('div');bar.id='gus-top-bar';
          var label=document.createElement('span');label.id='gus-top-label';
          var btn=document.createElement('button');btn.type='button';btn.id='gus-top-toggle';
          btn.addEventListener('click',function(){
            var now=read('gus.board.topCollapsed')==='1';
            store('gus.board.topCollapsed',now?'0':'1');
            topBar();
          });
          var hint=document.createElement('span');hint.id='gus-top-hint';hint.textContent='Cards filter \u00B7 \u25B2 collapse \u00B7 drag edge to resize';
          hint.style.cssText='font:400 11px system-ui;opacity:.75';
          var grip=document.createElement('div');grip.id='gus-top-grip';
          grip.title='Drag to resize board header height';
          grip.setAttribute('aria-label','Drag to resize board header height');
          grip.style.cssText='position:absolute;left:0;right:0;bottom:-4px;height:9px;cursor:ns-resize;touch-action:none';
          grip.addEventListener('pointerdown',function(ev){
            ev.preventDefault();ev.stopPropagation();
            var startY=ev.clientY;
            var startH=Number(read('gus.board.topHeight')||0)||0;
            var tops=document.querySelectorAll('.gus-top-region');
            var base=startH||Array.prototype.reduce.call(tops,function(a,el){return a+el.getBoundingClientRect().height;},0);
            function move(e2){
              var h=Math.max(0,Math.min(600,Math.round(base+(e2.clientY-startY))));
              store('gus.board.topHeight',String(h));
              if(h<=8){store('gus.board.topCollapsed','1');}
              else{store('gus.board.topCollapsed','0');}
              topBar();
            }
            function up(){document.removeEventListener('pointermove',move,true);document.removeEventListener('pointerup',up,true);}
            document.addEventListener('pointermove',move,true);
            document.addEventListener('pointerup',up,true);
          });
          bar.style.position='sticky';
          bar.appendChild(label);bar.appendChild(hint);bar.appendChild(btn);bar.appendChild(grip);
          document.body.insertBefore(bar,document.body.firstChild);
        }
        collapsed=read('gus.board.topCollapsed')==='1';
        var rows=Math.max(0,document.querySelectorAll('table tr').length-1);
        var labelEl=document.getElementById('gus-top-label');
        if(labelEl)labelEl.textContent='Endeavor board · '+rows+' rows';
        var btnEl=document.getElementById('gus-top-toggle');
        if(btnEl){btnEl.textContent=collapsed?'\u25BC':'\u25B2';btnEl.title=collapsed?'Expand board header':'Collapse board header';btnEl.setAttribute('aria-label',btnEl.title);btnEl.setAttribute('aria-expanded',String(!collapsed));}
        // Everything above the board table (ops cards,
        // search, views, columns, reparent header) is the
        // collapsible top: walk ancestors of the table and
        // mark preceding siblings, presentation only.
        var node=table;
        while(node&&node!==document.body){
          var sib=node.previousElementSibling;
          while(sib){
            if(sib.id!=='gus-top-bar'&&sib.id!=='gus-scroll-btns'){
              sib.classList.add('gus-top-region');
              sib.classList.toggle('gus-top-hidden',collapsed);
              var cap=Number(read('gus.board.topHeight')||0);
              if(!collapsed&&cap>8){sib.style.maxHeight=cap+'px';sib.style.overflowY='auto';}
              else{sib.style.maxHeight='';sib.style.overflowY='';}
            }
            sib=sib.previousElementSibling;
          }
          node=node.parentElement;
        }
      }
      function widest(){
        var best=document.scrollingElement,bestOver=0;
        document.querySelectorAll('*').forEach(function(el){
          var over=el.scrollWidth-el.clientWidth;
          if(over>bestOver&&el.clientWidth>200){bestOver=over;best=el;}
        });
        return best;
      }
      function buttons(){
        var box=document.getElementById('gus-scroll-btns');
        var show=cfg.scrollbar&&document.querySelector('table');
        if(!show){if(box)box.style.display='none';return;}
        if(!box){
          box=document.createElement('div');box.id='gus-scroll-btns';
          [['◀',-420,'Scroll board left'],['▶',420,'Scroll board right']]
          .forEach(function(spec){
            var b=document.createElement('button');b.type='button';
            b.textContent=spec[0];b.title=spec[2];
            b.setAttribute('aria-label',spec[2]);
            b.addEventListener('click',function(){
              var el=widest();
              if(el)el.scrollBy({left:spec[1],behavior:'smooth'});
            });
            box.appendChild(b);
          });
          var reset=document.createElement('button');reset.type='button';
          reset.textContent='↺';reset.title='Reset column widths';
          reset.setAttribute('aria-label','Reset column widths');
          reset.addEventListener('click',function(){resetWidths();});
          box.appendChild(reset);
          document.body.appendChild(box);
        }
        box.style.display='flex';
      }
      var timer=null;
      function schedule(){
        if(timer)return;
        timer=setTimeout(function(){timer=null;apply();},300);
      }
      function start(){
        apply();
        if(document.body){
          new MutationObserver(schedule).observe(document.body,
            {childList:true,subtree:true});
        }
      }
      if(document.readyState==='loading'){
        document.addEventListener('DOMContentLoaded',start);
      }else{start();}
    })();
    """#
}

struct BoardRow: Decodable, Identifiable {
    let id: Int
    let title: String
    let status: String?
    let priority: Int?
    let owners: [String]?
    let next_todo: String?
    let todo_owner: String?
    let due_date: String?
    let parent_id: Int?
    let revenuePotential: Double?
    let revenueActual: Double?
    var isDone: Bool {
        let s = (status ?? "").lowercased()
        return s.contains("done") || s.contains("complete") || s == "closed"
    }
    var isBlockerish: Bool {
        title.uppercased().hasPrefix("BLOCKER:") || title.uppercased().hasPrefix("DECISION:")
    }

    // Tolerant decode (v0.100.4, Glenn field error "data
    // couldn't be read because it isn't in the correct
    // format" after pasting a fresh Portal token): the
    // Portal wraps rows in an ok/result envelope and
    // field types vary (owners array or comma string,
    // id/priority/parent_id Int or String). Unknown
    // fields are ignored; missing optionals stay nil.
    private enum CodingKeys: String, CodingKey {
        case id, title, name, status, priority, owners
        case next_todo, todo_owner, due_date, parent_id
        case revenue_potential, revenuePotential, revenue
        case revenue_actual, revenueActual
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = Self.flexInt(c, .id) ?? 0
        title = Self.flexString(c, .title)
            ?? Self.flexString(c, .name) ?? "(untitled)"
        status = Self.flexString(c, .status)
        priority = Self.flexInt(c, .priority)
        if let list = try? c.decode([String].self, forKey: .owners) {
            owners = list
        } else if let joined = Self.flexString(c, .owners) {
            owners = joined.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        } else {
            owners = nil
        }
        next_todo = Self.flexString(c, .next_todo)
        todo_owner = Self.flexString(c, .todo_owner)
        due_date = Self.flexString(c, .due_date)
        parent_id = Self.flexInt(c, .parent_id)
        revenuePotential = Self.flexDouble(c, .revenue_potential)
            ?? Self.flexDouble(c, .revenuePotential)
            ?? Self.flexDouble(c, .revenue)
        revenueActual = Self.flexDouble(c, .revenue_actual)
            ?? Self.flexDouble(c, .revenueActual)
    }

    private static func flexDouble(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys) -> Double? {
        if let v = try? c.decode(Double.self, forKey: key) { return v }
        if let s = try? c.decode(String.self, forKey: key) {
            return Double(s.filter { $0.isNumber || $0 == "." || $0 == "-" })
        }
        return nil
    }

    private static func flexInt(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys) -> Int? {
        if let v = try? c.decode(Int.self, forKey: key) { return v }
        if let s = try? c.decode(String.self, forKey: key) {
            return Int(s.trimmingCharacters(in: .whitespaces))
        }
        if let d = try? c.decode(Double.self, forKey: key) { return Int(d) }
        return nil
    }

    private static func flexString(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys) -> String? {
        if let s = try? c.decode(String.self, forKey: key) { return s }
        if let v = try? c.decode(Int.self, forKey: key) { return String(v) }
        return nil
    }
}

/// Envelope-tolerant list: bare array, {endeavors:[...]},
/// or wrapped {ok:true,result:{endeavors:[...]}} /
/// {data:...} (the Portal's real shape), recursively.
private struct BoardRowListResponse: Decodable {
    let endeavors: [BoardRow]?
    private enum CodingKeys: String, CodingKey {
        case endeavors, result, data, items, rows
    }
    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let arr = try? single.decode([BoardRow].self) {
            endeavors = arr
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let rows = try? c.decode([BoardRow].self, forKey: .endeavors) {
            endeavors = rows
            return
        }
        for key in [CodingKeys.result, .data, .items, .rows] {
            if let rows = try? c.decode([BoardRow].self, forKey: key) {
                endeavors = rows
                return
            }
            if let nested = try? c.decode(BoardRowListResponse.self, forKey: key),
               let rows = nested.endeavors {
                endeavors = rows
                return
            }
        }
        endeavors = nil
    }
}

/// Minimal Portal REST client. Named User-Agent (the Portal
/// refuses default library UAs), Bearer per-user token,
/// redirects left to URLSession's default for GET reads; the
/// server scopes every row to the credential's tenant.
struct BoardClient {
    enum BoardError: Error, LocalizedError {
        case notConnected
        case http(Int)
        case badShape(String)
        var errorDescription: String? {
            switch self {
            case .notConnected: return "Board not connected — paste your Portal token first."
            case .http(let code):
                return code == 401 || code == 403
                    ? "Portal answered \(code) — the token was rejected (it may have been regenerated). Paste a fresh token."
                    : "Portal answered \(code) — check the token and try again."
            case .badShape(let shape):
                return "Portal answered, but the board data shape wasn't recognized (\(shape)). The token may be fine — report this shape."
            }
        }
    }

    private func request(_ path: String, method: String = "GET",
                         body: [String: Any]? = nil) async throws -> Data {
        guard BoardSettings.isConnected,
              let url = URL(string: "https://portal.startekenterprises.com/api" + path)
        else { throw BoardError.notConnected }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(BoardSettings.token.trimmingCharacters(in: .whitespaces))",
                     forHTTPHeaderField: "authorization")
        req.setValue("GUS-Board/1.0 (StarTek-Portal-Agent/1.0)",
                     forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw BoardError.http(code) }
        return data
    }

    func activeRows() async throws -> [BoardRow] {
        try await rows("/endeavors?status=Active")
    }
    func allRows() async throws -> [BoardRow] {
        if let all = try? await rows("/endeavors"), !all.isEmpty { return all }
        return try await activeRows()
    }
    private func rows(_ path: String) async throws -> [BoardRow] {
        let data = try await request(path)
        if let wrapped = try? JSONDecoder().decode(BoardRowListResponse.self, from: data),
           let rows = wrapped.endeavors { return rows }
        let shape: String
        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            shape = "top-level keys: " + obj.keys.sorted().joined(separator: ", ")
        } else if (try? JSONSerialization.jsonObject(with: data)) is [Any] {
            shape = "top-level array"
        } else {
            shape = "not JSON, \(data.count) bytes"
        }
        throw BoardError.badShape(shape)
    }

    /// One write; returns the server Shield/audit receipt id
    /// when the response carries one.
    @discardableResult
    func write(_ path: String, body: [String: Any]) async throws -> String? {
        let data = try await request(path, method: "POST", body: body)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let result = json?["result"] as? [String: Any]
        let shield = (json?["shield"] as? [String: Any])
            ?? (result?["shield"] as? [String: Any])
        return shield?["receipt_id"] as? String
    }
}

struct BoardView: View {
    @State private var rows: [BoardRow] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var receiptText: String?
    @State private var tokenDraft = ""
    @State private var path: [BoardDestination] = []
    @State private var connected = BoardSettings.isConnected
    @State private var allRows: [BoardRow] = []
    @State private var filter: BoardFilter?
    @State private var selectedRow: BoardRow?
    @AppStorage("gus.board.statsBanner") private var statsBanner = "full"
    @AppStorage("gus.board.rowHeight") private var rowHeight = "compact"
    @AppStorage("gus.defcon.level") private var defconLevel = 5
    @ObservedObject private var cloud = CloudIdentityStore.shared

    private var blockers: [BoardRow] {
        rows.filter { $0.isBlockerish || ($0.priority ?? 9) <= 1 }
            .sorted { ($0.due_date ?? "9999", $0.priority ?? 9) < ($1.due_date ?? "9999", $1.priority ?? 9) }
    }
    private var waiting: [BoardRow] {
        rows.filter { $0.todo_owner != nil && $0.isBlockerish }
    }

    /// Rows behind the tapped highlight card (v0.100.13).
    private var filteredRows: [BoardRow] {
        guard let filter else { return [] }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        let today = fmt.string(from: Date())
        let open = statsSource.filter { !$0.isDone }
        let picked: [BoardRow]
        switch filter {
        case .p1: picked = open.filter { ($0.priority ?? 9) <= 1 }
        case .waiting: picked = open.filter { $0.isBlockerish }
        case .overdue: picked = open.filter { ($0.due_date ?? "9999") < today }
        case .done: picked = statsSource.filter { $0.isDone }
        case .revenuePotential:
            picked = statsSource.filter { ($0.revenuePotential ?? 0) > 0 }
        case .revenueActual:
            picked = statsSource.filter { ($0.revenueActual ?? 0) > 0 }
        }
        return picked.sorted {
            ($0.priority ?? 9, $0.due_date ?? "9999", $0.title)
                < ($1.priority ?? 9, $1.due_date ?? "9999", $1.title)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if !connected {
                    connectState
                } else {
                    glanceList
                }
            }
            .navigationTitle("Endeavor board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if connected {
                    ToolbarItem(placement: .topBarLeading) {
                        HStack(spacing: 3) {
                            Image(systemName: "shield.fill")
                            Text("\(defconLevel)").font(.headline)
                        }
                        .accessibilityLabel("DEFCON \(defconLevel)")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { Task { await load() } } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .navigationDestination(for: BoardDestination.self) { dest in
                switch dest {
                case .portal:
                    BoardWebPage(title: "Endeavor board",
                                 urlString: BoardSettings.portalURL)
                case .intake:
                    BoardWebPage(title: "Intake portal",
                                 urlString: BoardSettings.intakeURL)
                }
            }
            .sheet(item: $selectedRow) { row in
                BoardRowDetail(row: row) { action in
                    await write(action == .claim ? "/claim_rows" : "/release_rows",
                                ["ids": [row.id]],
                                "\(action == .claim ? "Claimed" : "Released") #\(row.id)")
                }
            }
            .task { if connected { await load() } }
        }
    }

    private var connectState: some View {
        Form {
            Section {
                Text("Connect your Endeavor board")
                    .font(.headline)
                Text("Paste your personal Portal token. It lives in this iPhone's Keychain — never in the app, never shown back. Google cloud identity is signed in separately (Login / Settings → Cloud account); its JWT is ready for board, but the Portal doesn't accept it yet, so this token still carries board data. Until you connect, no board data is shown.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                SecureField("Portal token", text: $tokenDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Connect") {
                    BoardSettings.token = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    tokenDraft = ""
                    connected = BoardSettings.isConnected
                    Task { await load() }
                }
                .disabled(tokenDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            cloudBoardSection
        }
    }

    /// Cloud identity vs board auth, said plainly
    /// (v0.100.40 prep): role/tenant when signed in, JWT
    /// ready for board, Portal JWT acceptance NOT yet
    /// server-side — the pasted Portal token still carries
    /// every board read and write. Never claim otherwise.
    @ViewBuilder
    private var cloudBoardSection: some View {
        if let identity = cloud.identity {
            Section("Cloud identity") {
                Text(identity.summaryLine)
                    .font(.footnote)
                Text(cloud.hasCloudJWT
                     ? "Board-via-JWT status: JWT ready for board, but the Portal doesn't accept it yet — board data above still uses your pasted Portal token."
                     : "Board-via-JWT status: no cloud JWT stored yet, and the Portal doesn't accept one yet — board data still uses your pasted Portal token.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("One sign-in: this Google account is your GUS sign-in on phone, Mac and web. The board opens directly; the Portal web board may still ask for its own sign-in until it accepts the Google session — that's a server step, not a second account, and Open full board in Safari stays one tap away. GUS board tools connect on the Mac: Settings, Devices & identity, Connect GUS to board — one tap with Google sign-in. Keys are long-lived (365 days when minted) with a refresh FYI 30 days before expiry in Keys & connections there; values are never shown.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statsSource: [BoardRow] { allRows.isEmpty ? rows : allRows }
    private var statCards: [(BoardFilter, String, String)] {
        let open = statsSource.filter { !$0.isDone }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        let today = fmt.string(from: Date())
        func money(_ v: Double) -> String {
            v == 0 ? "$0" : "$" + NumberFormatter.localizedString(
                from: NSNumber(value: v), number: .decimal)
        }
        return [
            (.p1, "\(open.filter { ($0.priority ?? 9) <= 1 }.count)", "P1 OPEN"),
            (.waiting, "\(open.filter { $0.isBlockerish }.count)", "WAITING / BLOCKED"),
            (.overdue, "\(open.filter { ($0.due_date ?? "9999") < today }.count)", "OVERDUE"),
            (.done, "\(statsSource.filter { $0.isDone }.count)", "DONE"),
            (.revenuePotential, money(statsSource.compactMap { $0.revenuePotential }.reduce(0, +)), "REVENUE POTENTIAL"),
            (.revenueActual, money(statsSource.compactMap { $0.revenueActual }.reduce(0, +)), "REVENUE ACTUAL"),
        ]
    }

    private var glanceList: some View {
        List {
            Section {
                HStack {
                    Text("Endeavor board · \(statsSource.count) rows")
                        .font(.caption).fontWeight(.semibold)
                    Spacer()
                    Menu(statsBanner == "hidden" ? "Stats hidden"
                         : statsBanner == "mini" ? "Stats: mini" : "Stats: full") {
                        Button("Full") { statsBanner = "full" }
                        Button("Minimize") { statsBanner = "mini" }
                        Button("Hide") { statsBanner = "hidden" }
                    }
                    .font(.caption2)
                }
                if statsBanner == "mini" {
                    Text(statCards.map { "\($0.1) \($0.2.lowercased())" }
                        .joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary)
                } else if statsBanner != "hidden" {
                    // Vertical highlight squares (v0.100.13):
                    // full-width, tap to filter the list below,
                    // tap again to clear.
                    VStack(spacing: 8) {
                        ForEach(statCards, id: \.0) { card in
                            Button {
                                filter = filter == card.0 ? nil : card.0
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(card.1).font(.title3).fontWeight(.bold)
                                        Text(card.2).font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: filter == card.0
                                          ? "checkmark.circle.fill" : "chevron.right")
                                        .foregroundStyle(filter == card.0
                                                         ? Color.accentColor : .secondary)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10)
                                    .fill(Color.primary.opacity(
                                        filter == card.0 ? 0.12 : 0.06)))
                                .overlay(RoundedRectangle(cornerRadius: 10)
                                    .stroke(filter == card.0
                                            ? Color.accentColor : .clear,
                                            lineWidth: 1.5))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(card.2): \(card.1). Tap to filter.")
                        }
                    }
                }
            }
            if let errorText {
                Section { Text(errorText).foregroundStyle(.red).font(.footnote) }
            }
            if let receiptText {
                Section { Text(receiptText).font(.footnote).foregroundStyle(.secondary) }
            }
            cloudBoardSection
            Section {
                if let url = URL(string: BoardSettings.portalURL) {
                    Link(destination: url) {
                        Label("Open full board in Safari",
                              systemImage: "safari")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Text("Full functionality lives in the cloud board. This phone view is highlights + details; a few actions work here.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let filter {
                Section {
                    HStack {
                        Text(filter.title).fontWeight(.semibold)
                        Spacer()
                        Button("Show all") { self.filter = nil }
                            .font(.footnote)
                    }
                    if filteredRows.isEmpty && !loading {
                        Text("Nothing here.").foregroundStyle(.secondary)
                    }
                    ForEach(filteredRows) { row in rowView(row) }
                }
            } else {
                Section("Blockers & decisions") {
                    if blockers.isEmpty && !loading {
                        Text("Nothing blocking.").foregroundStyle(.secondary)
                    }
                    ForEach(blockers) { row in rowView(row) }
                }
                Section("Waiting on you") {
                    if waiting.isEmpty && !loading {
                        Text("Nothing waiting.").foregroundStyle(.secondary)
                    }
                    ForEach(waiting) { row in rowView(row) }
                }
            }
            Section("Full views") {
                NavigationLink(value: BoardDestination.portal) {
                    Label("Full Endeavor board (in app)", systemImage: "list.bullet.rectangle")
                }
                NavigationLink(value: BoardDestination.intake) {
                    Label("Intake portal", systemImage: "tray.and.arrow.down")
                }
            }
            Section {
                Button("Disconnect Endeavor board", role: .destructive) {
                    BoardSettings.token = ""
                    rows = []
                    path = []
                    connected = false
                }
            }
        }
        .overlay { if loading { ProgressView() } }
    }

    private func rowView(_ row: BoardRow) -> some View {
        Button { selectedRow = row } label: {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).font(.subheadline).fontWeight(.medium)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if let next = row.next_todo, !next.isEmpty {
                        Text(next).font(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(rowHeight == "compact" ? 2
                                       : rowHeight == "normal" ? 4 : nil)
                    }
                    HStack(spacing: 8) {
                        if let due = row.due_date { Text("Due \(due)") }
                        if let owner = row.todo_owner { Text("Waiting: \(owner)") }
                        Text("#\(row.id)")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens details. Claim and Release live inside.")
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            rows = try await BoardClient().activeRows()
            allRows = (try? await BoardClient().allRows()) ?? rows
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func write(_ path: String, _ body: [String: Any], _ label: String) async {
        do {
            let receipt = try await BoardClient().write(path, body: body)
            receiptText = receipt.map { "\(label) · receipt \($0)" } ?? label
            await load()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Highlight-card filters (v0.100.13): tapping a vertical
/// card filters the list to the rows behind that number.
enum BoardFilter: String, Hashable {
    case p1, waiting, overdue, done, revenuePotential, revenueActual
    var title: String {
        switch self {
        case .p1: return "P1 open"
        case .waiting: return "Waiting / blocked"
        case .overdue: return "Overdue"
        case .done: return "Done"
        case .revenuePotential: return "Revenue potential"
        case .revenueActual: return "Revenue actual"
        }
    }
}

enum BoardRowAction { case claim, release }

/// Row detail sheet (v0.100.13): every field first, then
/// Claim/Release — only here, each behind a confirmation
/// naming the exact row (Glenn: too powerful from the list
/// without seeing more details).
struct BoardRowDetail: View {
    let row: BoardRow
    let perform: (BoardRowAction) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pending: BoardRowAction?
    @State private var working = false

    var body: some View {
        NavigationStack {
            List {
                Section { Text(row.title).font(.headline) }
                Section("Details") {
                    detailRow("Status", row.status)
                    detailRow("Priority", row.priority.map { "P\($0)" })
                    detailRow("Owners", row.owners?.joined(separator: ", "))
                    detailRow("Next todo", row.next_todo)
                    detailRow("Todo owner / waiting on", row.todo_owner)
                    detailRow("Due", row.due_date)
                    detailRow("Parent", row.parent_id.map { "#\($0)" })
                    detailRow("Revenue potential",
                              row.revenuePotential.map { "$\(Int($0))" })
                    detailRow("Revenue actual",
                              row.revenueActual.map { "$\(Int($0))" })
                    detailRow("Row", "#\(row.id)")
                }
                Section {
                    Button("Claim this row") { pending = .claim }
                    Button("Release this row") { pending = .release }
                    if let url = URL(string: BoardSettings.portalURL) {
                        Link(destination: url) {
                            Label("Open full board in Safari",
                                  systemImage: "safari")
                        }
                    }
                } footer: {
                    Text("Claim/Release ask first and name the row. Everything else — editing, filters, columns — is in the full board.")
                }
            }
            .navigationTitle("Endeavor #\(row.id)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
            .confirmationDialog(
                pending == .claim ? "Claim this row?" : "Release this row?",
                isPresented: Binding(get: { pending != nil },
                                     set: { if !$0 { pending = nil } }),
                titleVisibility: .visible) {
                if let action = pending {
                    Button(action == .claim ? "Claim #\(row.id)" : "Release #\(row.id)") {
                        pending = nil
                        working = true
                        Task {
                            await perform(action)
                            working = false
                            dismiss()
                        }
                    }
                }
                Button("Cancel", role: .cancel) { pending = nil }
            } message: {
                Text("\(row.title) (#\(row.id))")
            }
            .overlay { if working { ProgressView() } }
        }
    }

    @ViewBuilder
    private func detailRow(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.subheadline)
            }
        }
    }
}

/// Pushed destinations inside the Board tab (v0.100.4).
/// A push, not a sheet: the page stays put until the
/// operator taps Back to the glance — nothing auto-dismisses.
enum BoardDestination: Hashable {
    case portal
    case intake
}

/// Embedded portal/intake page, pushed full-screen in the
/// Board tab. Persistent data store, so the login session
/// survives across visits; Back returns to the glance,
/// reload is explicit, browser is the secondary escape.
struct BoardWebPage: View {
    let title: String
    let urlString: String
    @State private var reloadToken = 0
    /// Mobile layout by default (mobile UA); Desktop site
    /// is an explicit, remembered choice (v0.100.13).
    @AppStorage("gus.board.desktopSite") private var desktopSite = false
    @AppStorage("gus.board.wrapNotes") private var wrapNotes = true
    @AppStorage("gus.board.rowHeight") private var rowHeight = "compact"
    @AppStorage("gus.defcon.level") private var defconLevel = 5
    @AppStorage("gus.board.alwaysScrollbar") private var alwaysScrollbar = true
    @AppStorage("gus.board.stickyFirstColumn") private var stickyFirstColumn = true
    @AppStorage("gus.board.columnPreset") private var columnPreset = "readable"
    @AppStorage("gus.board.columnReset") private var columnReset = ""

    var body: some View {
        BoardWebView(urlString: urlString, reloadToken: reloadToken,
                     desktopSite: desktopSite, wrapNotes: wrapNotes,
                     rowHeight: rowHeight, alwaysScrollbar: alwaysScrollbar,
                     stickyFirstColumn: stickyFirstColumn,
                     columnPreset: columnPreset, columnReset: columnReset)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { reloadToken += 1 } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Reload")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Toggle("Desktop site", isOn: $desktopSite)
                        Toggle("Wrap notes", isOn: $wrapNotes)
                        Picker("Row height", selection: $rowHeight) {
                            Text("Compact").tag("compact")
                            Text("Normal").tag("normal")
                            Text("Expanded").tag("expanded")
                        }
                        Toggle("Always show scrollbar", isOn: $alwaysScrollbar)
                        Toggle("Sticky first column", isOn: $stickyFirstColumn)
                        Picker("Column widths", selection: $columnPreset) {
                            Text("Compact").tag("compact")
                            Text("Readable").tag("readable")
                            Text("Wide").tag("wide")
                        }
                        Button("Reset column widths") {
                            columnReset = "\(Date().timeIntervalSince1970)"
                            UserDefaults.standard.removeObject(
                                forKey: BoardDisplay.widthsKey)
                        }
                        if let url = URL(string: urlString) {
                            Link(destination: url) {
                                Label("Open in Safari", systemImage: "safari")
                            }
                        }
                    } label: {
                        Image(systemName: desktopSite
                              ? "desktopcomputer" : "iphone")
                    }
                    .accessibilityLabel(desktopSite
                        ? "Desktop site on" : "Mobile site")
                }
            }
    }
}


/// Board connecting state (v0.100.18, Glenn screenshot
/// 2026-12-25 23:32): first launch/login showed a dark
/// blank Portal landing page during the connect delay.
/// Pure SwiftUI overlay — NO WebGL/canvas (Glenn's Mac is
/// OpenCore Legacy Patcher; WebKit WebGL is broken there,
/// Firefox only). Fades out when board content loads;
/// stalls past ~15s get Retry + Open in Safari, and the
/// sign-in page is always reachable via "Show page".
enum BoardLoadState: Equatable {
    case connecting
    case ready
    case stalled
}

struct BoardConnectingOverlay: View {
    let state: BoardLoadState
    let urlString: String
    var onRetry: () -> Void
    var onShowPage: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spin = false
    @State private var pulse = false

    var body: some View {
        ZStack {
            Color(red: 0.04, green: 0.06, blue: 0.11)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.15), lineWidth: 3)
                        .frame(width: 72, height: 72)
                    Circle()
                        .trim(from: 0, to: 0.72)
                        .stroke(Color(red: 0.85, green: 0.72, blue: 0.42),
                                style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: 72, height: 72)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 28))
                        .foregroundColor(.white)
                        .scaleEffect(pulse ? 1.08 : 0.96)
                }
                Text(state == .stalled
                     ? "Still connecting to Endeavor board…"
                     : "Connecting to Endeavor board…")
                    .font(.headline).foregroundColor(.white)
                Text(state == .stalled
                     ? "The board is taking a while. Retry, open it in your browser, or show the sign-in page."
                     : "Signing in and loading your endeavors.")
                    .font(.caption).foregroundColor(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
                HStack(spacing: 12) {
                    if state == .stalled {
                        Button("Retry") { onRetry() }
                            .buttonStyle(.borderedProminent)
                        if let url = URL(string: urlString) {
                            Link("Open in Safari", destination: url)
                                .buttonStyle(.bordered)
                        }
                    }
                    Button("Show page") { onShowPage() }
                        .buttonStyle(.bordered)
                }
            }
            .padding(24)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) {
                spin = true
            }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Connecting to Endeavor board")
    }
}

struct BoardWebView: View {
    let urlString: String
    var reloadToken: Int = 0
    var desktopSite: Bool = false
    var wrapNotes: Bool = true
    var rowHeight: String = "compact"
    var alwaysScrollbar: Bool = true
    var stickyFirstColumn: Bool = true
    var columnPreset: String = "readable"
    var columnReset: String = ""
    @State private var loadState: BoardLoadState = .connecting
    @State private var attempt = 0
    @State private var dismissed = false

    var body: some View {
        ZStack {
            BoardWebViewRepresentable(
                urlString: urlString,
                reloadToken: reloadToken + attempt * 100000,
                desktopSite: desktopSite, wrapNotes: wrapNotes,
                rowHeight: rowHeight, alwaysScrollbar: alwaysScrollbar,
                stickyFirstColumn: stickyFirstColumn,
                columnPreset: columnPreset, columnReset: columnReset,
                onLoadState: { loadState = $0 })
            if loadState != .ready && !dismissed {
                BoardConnectingOverlay(
                    state: loadState, urlString: urlString,
                    onRetry: {
                        dismissed = false
                        loadState = .connecting
                        attempt += 1
                    },
                    onShowPage: { dismissed = true })
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.35), value: loadState)
        .animation(.easeOut(duration: 0.35), value: dismissed)
        .task(id: attempt) {
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            if !Task.isCancelled && loadState == .connecting {
                loadState = .stalled
            }
        }
        .onChange(of: urlString) { _ in
            dismissed = false
            loadState = .connecting
        }
    }
}

struct BoardWebViewRepresentable: UIViewRepresentable {
    let urlString: String
    var reloadToken: Int = 0
    var desktopSite: Bool = false
    var wrapNotes: Bool = true
    var rowHeight: String = "compact"
    var alwaysScrollbar: Bool = true
    var stickyFirstColumn: Bool = true
    var columnPreset: String = "readable"
    var columnReset: String = ""
    var onLoadState: (BoardLoadState) -> Void = { _ in }

    private var displayKey: String {
        "\(wrapNotes)|\(rowHeight)|\(alwaysScrollbar)|\(stickyFirstColumn)"
            + "|\(columnPreset)|\(columnReset)"
    }

    /// Mobile Safari UA by default so the Portal serves
    /// its mobile layout; desktop UA only on request.
    static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/18.0 Mobile/15E148 Safari/604.1"
    static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/18.0 Safari/605.1.15"

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var onLoadState: (BoardLoadState) -> Void = { _ in }
        var boardReady = false
        var lastReloadToken = 0
        var lastDesktopSite: Bool?
        var lastDisplayKey = ""

        /// Dragged column widths posted by the page
        /// (v0.100.15) land in Settings storage; the
        /// display enum accepts only a bounded
        /// string-to-number map, nothing else.
        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "gusBoardWidths",
                  let text = message.body as? String
            else { return }
            BoardDisplay.storeWidths(fromPosted: text)
        }

        func webView(_ webView: WKWebView,
                     didStartProvisionalNavigation navigation: WKNavigation!) {
            if !boardReady {
                DispatchQueue.main.async { self.onLoadState(.connecting) }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // The Portal landing page ("Phase 1 — open the
            // endeavors board") is not board content: keep
            // the connecting overlay (Show page reaches the
            // sign-in link) until a table/board loads.
            webView.evaluateJavaScript(
                "(document.body?document.body.innerText.slice(0,4000):'') + '|' + document.querySelectorAll('table').length"
            ) { [weak self] result, _ in
                guard let self else { return }
                let text = (result as? String) ?? ""
                let landing = text.contains("StarTek Portal Phase 1")
                    && text.hasSuffix("|0")
                if !landing {
                    self.boardReady = true
                    DispatchQueue.main.async { self.onLoadState(.ready) }
                }
            }
        }

        func webView(_ webView: WKWebView,
                     didFail navigation: WKNavigation!, withError error: Error) {
            if !boardReady {
                DispatchQueue.main.async { self.onLoadState(.stalled) }
            }
        }

        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            if !boardReady {
                DispatchQueue.main.async { self.onLoadState(.stalled) }
            }
        }

    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        // Host-gated display script (v0.100.13): Portal
        // host only, presentation only, sign-in untouched.
        let host = URL(string: BoardSettings.portalURL)?.host ?? ""
        config.userContentController.add(context.coordinator,
                                         name: "gusBoardWidths")
        config.userContentController.addUserScript(WKUserScript(
            source: BoardDisplay.script(
                host: host, wrap: wrapNotes, rowHeight: rowHeight,
                scrollbar: alwaysScrollbar, sticky: stickyFirstColumn,
                columnPreset: columnPreset, columnReset: columnReset),
            injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        config.defaultWebpagePreferences.preferredContentMode =
            desktopSite ? .desktop : .mobile
        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.onLoadState = onLoadState
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = desktopSite
            ? Self.desktopUserAgent : Self.mobileUserAgent
        context.coordinator.lastDesktopSite = desktopSite
        context.coordinator.lastDisplayKey = displayKey
        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onLoadState = onLoadState
        if displayKey != context.coordinator.lastDisplayKey {
            context.coordinator.lastDisplayKey = displayKey
            webView.evaluateJavaScript(BoardDisplay.applyJS(
                wrap: wrapNotes, rowHeight: rowHeight,
                scrollbar: alwaysScrollbar, sticky: stickyFirstColumn,
                columnPreset: columnPreset, columnReset: columnReset))
        }
        if desktopSite != context.coordinator.lastDesktopSite {
            context.coordinator.lastDesktopSite = desktopSite
            webView.customUserAgent = desktopSite
                ? Self.desktopUserAgent : Self.mobileUserAgent
            webView.reload()
            return
        }
        if reloadToken != context.coordinator.lastReloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.reload()
        }
    }
}
