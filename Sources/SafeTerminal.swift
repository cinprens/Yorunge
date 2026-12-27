import Foundation
import Darwin
import CryptoKit

/// A deliberately small command language over the same filtered project view
/// as read_file. Nothing here is passed to a shell or an executable.
struct SafeTerminal {
    private enum Operation {
        case pwd, list(long:Bool, human:Bool), cat, lines(Int,Int), tail(Int), count(bytes:Bool)
        case search(String, numbered:Bool, insensitive:Bool, recursive:Bool)
    }
    private let operation:Operation
    private let handle:FileHandle
    private let scan:ProjectTools.Scan
    private let path:String
    private let file:Data?
    let digest:String

    private static let refused = Problem("Komut veya hedef güvenli okumaya uygun değil.")
    private static func parse(_ command:String) throws -> (Operation,String) {
        // Quotes may delimit a whole argument with spaces. No escapes, shell
        // expansion, globs, assignments, pipelines or concatenated fragments.
        var tokens=[String](), word="", quote:Character?, closed=false
        for c in command {
            if c==" " && quote == nil {
                if !word.isEmpty {tokens.append(word);word=""}
                closed=false
            } else if closed {throw refused}
            else if c=="'" || c=="\"" {
                if quote==c && !word.isEmpty {quote=nil;closed=true}
                else if word.isEmpty && quote==nil {quote=c}
                else {throw refused}
            } else {
                guard c.isLetter || c.isNumber || " _-./,".contains(c) else {throw refused}
                word.append(c)
            }
        }
        guard quote==nil else {throw refused}
        if !word.isEmpty {tokens.append(word)}
        guard let tool=tokens.first else {throw refused}
        var args=tokens.dropFirst()
        func flags(_ allowed:String) throws -> Set<Character> {
            var result=Set<Character>()
            while let flag=args.first,flag.hasPrefix("-") {
                guard flag.count>1,flag.dropFirst().allSatisfy(allowed.contains) else {throw refused}
                result.formUnion(flag.dropFirst())
                args=args.dropFirst()
            }
            return result
        }
        func number(_ text:String) throws -> Int {
            guard text.allSatisfy(\.isNumber),let n=Int(text),(1...262144).contains(n) else {throw refused}
            return n
        }
        let op:Operation
        var optionalPath=false
        switch tool {
        case "pwd","/bin/pwd":
            guard args.isEmpty else {throw refused}
            return (.pwd,".")
        case "ls","/bin/ls":
            let f=try flags("alAh1")
            op = .list(long:f.contains("l"),human:f.contains("h"))
            optionalPath=true
        case "cat","/bin/cat": op = .cat
        case "head","tail":
            var n=10
            if let flag=args.first,flag.hasPrefix("-") {
                args=args.dropFirst()
                if flag=="-n",let count=args.popFirst() {n=try number(count)}
                else {n=try number(String(flag.dropFirst(flag.hasPrefix("-n") ? 2:1)))}
            }
            op = tool=="head" ? .lines(1,n):.tail(n)
        case "wc":
            guard let flag=args.popFirst(),flag=="-l" || flag=="-c" else {throw refused}
            op = .count(bytes:flag=="-c")
        case "sed":
            guard args.popFirst()=="-n",let range=args.popFirst(),range.last=="p" else {throw refused}
            let pair=range.dropLast().split(separator:",",omittingEmptySubsequences:false)
            guard pair.count==1 || pair.count==2 else {throw refused}
            let first=try number(String(pair[0])),last=try number(String(pair.last!))
            guard first<=last else {throw refused}
            op = .lines(first,last)
        case "grep","rg":
            let f=try flags(tool=="rg" ? "niF":"niFr")
            guard let query=args.popFirst(),query.utf8.count<=256,
                  !query.trimmingCharacters(in:.whitespaces).isEmpty,
                  !query.contains(".") || f.contains("F") else {throw refused}
            optionalPath=tool=="rg" || f.contains("r")
            op = .search(query,numbered:f.contains("n"),insensitive:f.contains("i"),recursive:optionalPath)
        default: throw refused
        }
        if optionalPath && args.isEmpty {return (op,".")}
        guard args.count==1,let path=args.first,!path.hasPrefix("-"),!path.hasPrefix("/"),
              !path.contains("//") else {throw refused}
        return (op,path)
    }

    init(command:String, root:String, identity:stat) throws {
        let (op,target)=try Self.parse(command)
        let parts=try ProjectTools.components(target)
        let scan=ProjectTools.Scan(device:identity.st_dev)
        var fd=try ProjectTools.openRoot(URL(fileURLWithPath:root,isDirectory:true))
        defer {if fd >= 0 {close(fd)}}
        var info=stat(),volume=statfs()
        guard fstat(fd,&info)==0,info.st_dev==identity.st_dev,info.st_ino==identity.st_ino,
              info.st_uid==geteuid(),info.st_flags & UInt32(UF_HIDDEN)==0,
              fstatfs(fd,&volume)==0,volume.f_flags & UInt32(MNT_LOCAL) != 0 else {throw Self.refused}
        var directory=true
        for part in parts {
            guard directory else {throw Self.refused}
            let child=try scan.openChild(fd,part)
            close(fd)
            (fd,directory)=child
        }
        guard fstat(fd,&info)==0 else {throw Self.refused}
        if directory {
            switch op {
            case .pwd,.list,.search(_,_,_,true): break
            default: throw Self.refused
            }
        } else if target.hasSuffix("/") || target.hasSuffix("/.") {throw Self.refused}
        let bytes=directory ? nil:try scan.read(fd)
        // Approval covers the exact command, root, target and (for a single
        // file) the checked bytes. runSafe uses that same reopened snapshot.
        let fields=["read-v1",root,String(identity.st_dev),String(identity.st_ino),command,String(info.st_ino)]
        var hash=SHA256()
        hash.update(data:Data(fields.joined(separator:"\0").utf8))
        if let bytes {hash.update(data:bytes)}
        digest=hash.finalize().map{String(format:"%02x",$0)}.joined()
        operation=op
        path=parts.isEmpty ? ".":parts.joined(separator:"/")
        file=bytes
        self.scan=scan
        handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        fd = -1
    }

    func output(root:String) throws -> String {
        let fd=handle.fileDescriptor
        switch operation {
        case .pwd: return root+"\n"
        case .list(let long,let human):
            func entry(_ name:String,_ child:Int32,_ directory:Bool) {
                var info=stat()
                guard fstat(child,&info)==0 else {return}
                let size=human ? ByteCountFormatter.string(fromByteCount:info.st_size,countStyle:.binary):String(info.st_size)
                let prefix=long ? (directory ? "d":"-")+String(info.st_mode & 0o777,radix:8)+"  "+size+"  ":""
                scan.append(prefix+name+(directory ? "/":""),limit:120)
            }
            if file != nil {entry(path,fd,false)}
            else {
                try scan.forEachChild(fd) { name,child,directory in
                    if directory || (try? scan.read(child)) != nil {entry(name,child,directory)}
                }
            }
            scan.rows.sort()
            return "Güvenli liste · Gizli ve kapsam dışı öğeler gösterilmez.\n"+scan.output(empty:"Klasör boş.")
        case .search(let query,let numbered,let insensitive,_):
            func search(_ data:Data,_ prefix:String) {
                var start=0,number=1
                while start<data.count && !scan.stopped {
                    if scan.expired {scan.stopped=true;break}
                    let end=data[start...].firstIndex(of:10) ?? data.count
                    let line=String(decoding:data[start..<end],as:UTF8.self)
                    if line.range(of:query,options:insensitive ? [.caseInsensitive,.literal]:.literal) != nil {
                        scan.append(prefix+(numbered ? "\(number):":"")+line,limit:80)
                    }
                    start=end+1;number+=1
                }
            }
            func walk(_ folder:Int32,_ prefix:String,_ depth:Int) throws {
                guard depth<=8 else {scan.incomplete=true;return}
                try scan.forEachChild(folder) { name,child,directory in
                    if directory {try? walk(child,prefix+name+"/",depth+1)}
                    else if let data=try? scan.read(child) {search(data,prefix+name+":")}
                }
            }
            if let file {search(file,"")}
            else {try walk(fd,path=="." ? "":path+"/",0)}
            guard !scan.rows.isEmpty || scan.incomplete || scan.stopped else {
                throw Problem("Çıkış kodu: 1\nGüvenli proje görünümünde eşleşme yok.")
            }
            return scan.output(empty:"Eşleşme yok.")
        default: break
        }
        guard let file else {throw Self.refused}
        switch operation {
        case .cat: return String(decoding:file,as:UTF8.self)
        case .count(let bytes):
            let count=bytes ? file.count:file.reduce(0){$0+($1==10 ? 1:0)}
            return "\(count) \(path)\n"
        case .lines(let first,let last):
            var start=0,number=1
            while start<file.count && number<first {
                start=(file[start...].firstIndex(of:10) ?? file.count)+1
                number+=1
            }
            guard start<file.count else {return ""}
            var end=start
            while end<file.count && number<=last {
                end=file[end...].firstIndex(of:10).map{$0+1} ?? file.count
                number+=1
            }
            return String(decoding:file[start..<end],as:UTF8.self)
        case .tail(let count):
            var remaining=count,start=file.count
            while start>0 {
                if file[start-1]==10 && start<file.count {
                    remaining-=1
                    if remaining==0 {break}
                }
                start-=1
            }
            return String(decoding:file[start...],as:UTF8.self)
        default: throw Self.refused
        }
    }
}
