import SwiftUI
import UniformTypeIdentifiers

struct FolderBackupView:View{
    @EnvironmentObject private var store:AppStore
    @AppStorage("nailong.backup.folder.name") private var folderName=""
    @State private var choose=false
    @State private var restoring=false
    @State private var busy=false
    @State private var status=""
    @State private var preview:BackupPreview?
    var body:some View{
        Form{
            Section("备份位置"){
                LabeledContent("目录",value:folderName.isEmpty ? "未选择":folderName)
                Button("选择文件夹 / iCloud Drive",icon:"folder.badge.plus"){restoring=false;choose=true}
                if !folderName.isEmpty{
                    Button("立即备份",icon:"icloud.and.arrow.up"){backup()}.disabled(busy)
                    Button("解除目录关联",role:.destructive){
                        UserDefaults.standard.removeObject(forKey:FolderBackupService.bookmarkKey);folderName=""
                    }
                }
            }
            Section("从另一台设备恢复"){
                Button("选择已有 .backup 文件夹",icon:"icloud.and.arrow.down"){restoring=true;choose=true}.disabled(busy)
                Text("在另一设备的文件 App 等待 iCloud 下载完成后，选择备份文件夹。合并默认保留本机同 ID 记录；覆盖恢复会先创建安全备份。").font(.footnote).foregroundStyle(.secondary)
            }
            if busy{ProgressView("正在处理备份")}
            if !status.isEmpty{Text(status).font(.caption).textSelection(.enabled)}
            Section("工作方式"){
                Text("备份包含数据清单与独立附件文件，不会直接共享 SQLite。每次创建独立版本，不自动删除旧备份。iCloud 同步由系统文件提供者负责；当前提供手动备份与恢复，不是双向实时同步。").font(.footnote).foregroundStyle(.secondary)
            }
        }.navigationTitle("文件夹备份")
            .fileImporter(isPresented:$choose,allowedContentTypes:[.folder]){result in
                do{
                    let url=try result.get()
                    if restoring{load(url)}
                    else{try FolderBackupService.remember(url);status="已关联 "+url.lastPathComponent}
                }catch{store.report(error)}
            }.sheet(item:$preview){p in RestoreSheet(preview:p)}
            .storeAlert()
    }
    private func backup(){
        let snapshot=store.data
        busy=true;status=""
        Task{
            defer{busy=false}
            do{
                let name=try await Task.detached(priority:.utility){
                    try FolderBackupService.create(snapshot,at:FolderBackupService.selected())
                }.value
                status="已创建 "+name
            }catch{store.report(error)}
        }
    }
    private func load(_ url:URL){
        busy=true
        Task{
            defer{busy=false}
            do{
                let d=try await Task.detached(priority:.utility){try FolderBackupService.read(url)}.value
                preview=BackupPreview(file:BackupFile(data:d))
            }catch{store.report(error)}
        }
    }
}
