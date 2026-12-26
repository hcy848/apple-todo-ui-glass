import SwiftUI

struct GitHubSyncSection: View {
    let store: FocusStore
    @State private var editing = false
    @State private var repository = ""
    @State private var token = ""

    var body: some View {
        Section {
            if let current = store.syncRepository {
                LabeledContent("私有仓库", value: current)
                Button("立即同步", systemImage: "arrow.clockwise") { store.syncNow() }
                    .disabled(store.syncRunning)
                Button("断开此设备", role: .destructive) { store.disconnectSync() }
            }
            Button(store.syncRepository == nil ? "连接私有仓库" : "更新连接", systemImage: "externaldrive.connected.to.line.below") {
                repository = store.syncRepository ?? ""
                token = ""
                editing = true
            }
            if store.syncRunning { ProgressView("正在同步") }
            if let status = store.syncStatus { Text(status).font(.footnote) }
        } header: {
            Text("GitHub 同步")
        } footer: {
            Text("同步待办、清单、每日完成状态、专注计划和已保存的记录。当前计时在发起设备继续。同步文件和历史版本对私有仓库的授权成员可见。")
        }
        .sheet(isPresented: $editing, onDismiss: { token = "" }) {
            NavigationStack {
                Form {
                    TextField("所有者/仓库名", text: $repository)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("GitHub 访问令牌", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("两台设备使用同一私有数据仓库。使用细粒度令牌，仅向该仓库授予 Contents 读写权限。题目、备注和专注记录会写入 GitHub。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let status = store.syncStatus { Text(status).font(.footnote) }
                }
                .navigationTitle("设置同步")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { editing = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("连接") {
                            if store.configureSync(repository: repository, token: token) { editing = false }
                        }.disabled(repository.isEmpty || token.isEmpty)
                    }
                }
            }
        }
    }
}
