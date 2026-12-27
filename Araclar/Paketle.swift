import Foundation
import JavaScriptCore
import CryptoKit

// Build only. No plugins, directory scanning, model or JavaScript runtime in
// the app's native catalog. Each page is a self-contained offline document.
let destination = URL(fileURLWithPath:CommandLine.arguments[1], isDirectory:true)
try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:true)
func source(_ name:String) throws -> String {
    try String(contentsOfFile:"Araclar/"+name,encoding:.utf8)
}
func identity(_ slug:String) -> String {
    var bytes = Array(SHA256.hash(data:Data(("local.yorunge.tools."+slug).utf8)).prefix(16))
    bytes[6] = bytes[6] & 15 | 128
    bytes[8] = bytes[8] & 63 | 128
    return bytes.enumerated().map { ([4,6,8,10].contains($0.offset) ? "-" : "") + String(format:"%02x",$0.element) }.joined()
}
let css=try source("stil.css"), core=try source("ortak.js"), ui=try source("ekran.js")
var catalog=[[String:Any]](), names=Set<String>(), ids=Set<String>()
for (module,category) in [("oyun","Oyun"), ("studyo","Stüdyo ve yapay zekâ"), ("gunluk","Günlük"), ("yazilim","Yazılım ve metin")] {
    let code=try source(module+".js")
    let js=JSContext()!
    js.exceptionHandler={_,error in
        fputs("\(module) · \(error?.toString() ?? "JS")\n",stderr)
        exit(1)
    }
    js.evaluateScript(core+"\n"+code)
    let encoded=js.evaluateScript("JSON.stringify(toolList.map(metadata))")!.toString()!
    let entries=try JSONSerialization.jsonObject(with:Data(encoded.utf8)) as! [[String:Any]]
    precondition(!entries.isEmpty)
    for var entry in entries {
        let slug=entry.removeValue(forKey:"id") as! String
        precondition(slug.range(of:"^[a-z]+-[a-z0-9-]+$",options:.regularExpression) != nil && ids.insert(slug).inserted,slug)
        let title=entry["name"] as! String
        for label in [title]+(entry["aliases"] as! [String]) {
            let key=label.folding(options:[.diacriticInsensitive,.caseInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US_POSIX"))
                .replacingOccurrences(of:"ı",with:"i")
            precondition(!key.isEmpty && label.utf8.count <= 80 && !label.contains("/") && !label.contains("\\"),label)
            precondition(names.insert(key).inserted,"Çakışan ad · "+label)
        }
        precondition((entry["purpose"] as! String).utf8.count < 240,slug)
        entry["id"]=identity(slug)
        entry["category"]=category
        entry["path"]=slug+".html"
        let script=core+"\n"+code+"\n"+ui
        precondition(!script.lowercased().contains("</script"))
        let html="""
        <!doctype html><html lang="tr"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Yörünge</title><style>\(css)</style></head>
        <body data-tool="\(slug)"><main></main><script>
        \(script)
        </script></body></html>
        """
        precondition(html.utf8.count <= 262144,slug)
        try Data(html.utf8).write(to:destination.appendingPathComponent(slug+".html"),options:.atomic)
        catalog.append(entry)
    }
}
try JSONSerialization.data(withJSONObject:catalog,options:[.prettyPrinted,.sortedKeys])
    .write(to:destination.appendingPathComponent("Katalog.json"),options:.atomic)
print("\(catalog.count) çevrimdışı araç hazır.")
