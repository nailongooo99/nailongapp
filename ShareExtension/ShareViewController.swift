import UIKit
import UniformTypeIdentifiers

/// Apple's extension sandbox disallows forcing the host app to launch. Stage a protected copy;
/// the app reviews it when opened and never restores a backup without explicit confirmation.
final class ShareViewController:UIViewController {
    private let status=UILabel()
    private let save=UIButton(type:.system)
    private let close=UIButton(type:.system)
    private var providers:[NSItemProvider]=[]
    private var successes=0
    private var problems:[String]=[]
    private var started=false
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let title=UILabel()
        title.text="分享到 nailong"
        title.font = .preferredFont(forTextStyle:.title2)
        title.textAlignment = .center
        status.numberOfLines=0
        status.textAlignment = .center
        status.font = .preferredFont(forTextStyle:.body)
        status.text="保存一份待处理文件。返回 nailong 后选择恢复备份、导入课表或创建笔记。"
        save.setTitle("保存到 nailong",for:.normal)
        save.titleLabel?.font = .preferredFont(forTextStyle:.headline)
        save.addTarget(self,action:#selector(stage),for:.touchUpInside)
        close.setTitle("取消",for:.normal)
        close.addTarget(self,action:#selector(done),for:.touchUpInside)
        let stack=UIStackView(arrangedSubviews:[title,status,save,close])
        stack.axis = .vertical;stack.spacing=20;stack.translatesAutoresizingMaskIntoConstraints=false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.leadingAnchor,constant:24),
            stack.trailingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.trailingAnchor,constant:-24),
            stack.centerYAnchor.constraint(equalTo:view.safeAreaLayoutGuide.centerYAnchor)
        ])
        preferredContentSize=CGSize(width:360,height:300)
        providers=(extensionContext?.inputItems as? [NSExtensionItem])?.flatMap{$0.attachments ?? []}.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) ||
            $0.hasItemConformingToTypeIdentifier(UTType.data.identifier) ||
            $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
        } ?? []
        if providers.isEmpty{status.text="没有可导入的内容。";save.isEnabled=false}
        else{status.text="收到 \(providers.count) 项分享内容。先暂存，稍后在 nailong 中确认导入。"}
    }
    @objc private func stage() {
        guard !started,!providers.isEmpty else{return}
        guard let directory=IncomingFiles.sharedDirectory() else {
            status.text="共享容器不可用，请检查 nailong 和分享扩展的 App Groups 签名。";return
        }
        started=true;save.isEnabled=false;close.isEnabled=false
        successes=0;problems=[]
        process(0,directory:directory)
    }
    private func process(_ index:Int,directory:URL){
        guard index<providers.count else{
            DispatchQueue.main.async {
                self.status.text="成功暂存 \(self.successes)/\(self.providers.count) 项。"+(self.problems.isEmpty ? "" : "\n失败："+self.problems.joined(separator:"；"))+"\n打开 nailong 后确认处理。"
                self.close.isEnabled=true;self.close.setTitle("完成",for:.normal)
            }
            return
        }
        let provider=providers[index]
        DispatchQueue.main.async{self.status.text="正在保存 \(index+1)/\(self.providers.count)…"}
        let completion:(Result<Void,Error>)->Void={[weak self] result in
            guard let self else{return}
            switch result{case .success:self.successes += 1;case .failure(let error):self.problems.append(error.localizedDescription)}
            self.process(index+1,directory:directory)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) &&
            !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier){
            provider.loadItem(forTypeIdentifier:UTType.url.identifier,options:nil){item,_ in
                let value=(item as? URL)?.absoluteString ?? (item as? String)
                if let value,let url=URL(string:value),["http","https"].contains(url.scheme ?? ""){
                    do{_=try IncomingFiles.stage(Data(value.utf8),name:"网页链接.txt",directory:directory);completion(.success(()))}
                    catch{completion(.failure(error))}
                }else{completion(.failure(IncomingFiles.error("无法读取网页地址")))}
            }
            return
        }
        let preferred=[UTType.json.identifier,UTType.pdf.identifier,UTType.image.identifier,UTType.audio.identifier,UTType.movie.identifier,UTType.plainText.identifier,UTType.data.identifier]
        let types=preferred.filter{provider.hasItemConformingToTypeIdentifier($0)}
        copy(provider,types:types,directory:directory,completion:completion)
    }
    private func copy(_ provider:NSItemProvider,types:[String],directory:URL,completion:@escaping(Result<Void,Error>)->Void){
        guard let type=types.first else{completion(.failure(IncomingFiles.error("无法读取分享内容")));return}
        provider.loadFileRepresentation(forTypeIdentifier:type){[weak self] url,_ in
            guard let self else{return}
            if let url{
                do{
                    var name=provider.suggestedName ?? url.lastPathComponent
                    if (name as NSString).pathExtension.isEmpty{
                        let ext=url.pathExtension.isEmpty ? (UTType(type)?.preferredFilenameExtension ?? "dat") : url.pathExtension
                        name += "."+ext
                    }
                    _=try IncomingFiles.stage(url,name:name,directory:directory);completion(.success(()))
                }catch{completion(.failure(error))}
            }else if type==UTType.plainText.identifier{
                provider.loadItem(forTypeIdentifier:type,options:nil){item,_ in
                    if let bytes=(item as? String).map({Data($0.utf8)}) ?? (item as? Data){
                        do{_=try IncomingFiles.stage(bytes,name:provider.suggestedName ?? "shared.txt",directory:directory);completion(.success(()))}
                        catch{completion(.failure(error))}
                    }else{self.copy(provider,types:Array(types.dropFirst()),directory:directory,completion:completion)}
                }
            }else{self.copy(provider,types:Array(types.dropFirst()),directory:directory,completion:completion)}
        }
    }
    @objc private func done(){extensionContext?.completeRequest(returningItems:nil,completionHandler:nil)}
}
