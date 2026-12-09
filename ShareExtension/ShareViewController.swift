import UIKit
import UniformTypeIdentifiers

/// Apple's extension sandbox disallows forcing the host app to launch. Stage a protected copy;
/// the app reviews it when opened and never restores a backup without explicit confirmation.
final class ShareViewController:UIViewController {
    private let status=UILabel()
    private let save=UIButton(type:.system)
    private let close=UIButton(type:.system)
    private var provider:NSItemProvider?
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
        provider=(extensionContext?.inputItems as? [NSExtensionItem])?.flatMap{$0.attachments ?? []}.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.json.identifier) ||
            $0.hasItemConformingToTypeIdentifier(UTType.data.identifier) ||
            $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
        })
        if provider == nil{status.text="没有可导入的文件。";save.isEnabled=false}
    }
    @objc private func stage() {
        guard !started,let provider else{return}
        guard let directory=IncomingFiles.sharedDirectory() else {
            status.text="共享容器不可用，请检查 nailong 和分享扩展的 App Groups 签名。";return
        }
        started=true;save.isEnabled=false;close.isEnabled=false;status.text="正在保存文件…"
        let choices=[UTType.json.identifier,UTType.plainText.identifier,UTType.data.identifier].filter{
            provider.hasItemConformingToTypeIdentifier($0)
        }
        copy(provider,types:choices,directory:directory)
    }
    private func copy(_ provider:NSItemProvider,types:[String],directory:URL) {
        guard let type=types.first else{finish(.failure(IncomingFiles.error("无法读取分享内容")));return}
        provider.loadFileRepresentation(forTypeIdentifier:type){[weak self] url,error in
            guard let self else{return}
            if let url {
                do {
                    var name=provider.suggestedName ?? url.lastPathComponent
                    if (name as NSString).pathExtension.isEmpty {
                        name += "."+(UTType(type)?.preferredFilenameExtension ?? "json")
                    }
                    _=try IncomingFiles.stage(url,name:name,directory:directory)
                    self.finish(.success(()))
                }catch{self.finish(.failure(error))}
            } else if type==UTType.plainText.identifier {
                provider.loadItem(forTypeIdentifier:type,options:nil){item,_ in
                    if let string=item as? String {
                        do{
                            _=try IncomingFiles.stage(Data(string.utf8),name:provider.suggestedName ?? "shared.txt",directory:directory)
                            self.finish(.success(()))
                        }catch{self.finish(.failure(error))}
                    }else if let data=item as? Data {
                        do{
                            _=try IncomingFiles.stage(data,name:provider.suggestedName ?? "shared.txt",directory:directory)
                            self.finish(.success(()))
                        }catch{self.finish(.failure(error))}
                    }else {self.copy(provider,types:Array(types.dropFirst()),directory:directory)}
                }
            }else {self.copy(provider,types:Array(types.dropFirst()),directory:directory)}
        }
    }
    private func finish(_ result:Result<Void,Error>) {
        DispatchQueue.main.async {
            self.close.isEnabled=true
            switch result {
            case .success:
                self.status.text="已保存。请打开 nailong，在待处理文件中确认操作。原数据库没有被修改。"
                self.close.setTitle("完成",for:.normal)
            case .failure(let error):
                self.status.text=error.localizedDescription
                self.save.isEnabled=true
                self.started=false
            }
        }
    }
    @objc private func done(){extensionContext?.completeRequest(returningItems:nil,completionHandler:nil)}
}
