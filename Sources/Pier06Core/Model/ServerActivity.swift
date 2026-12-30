import Foundation

/// 只把确认过的工具或程序名映射成动作。命令和主机信息都不进入会话快照。
enum ServerActivity: String {
    case deployment = "部署"
    case remote = "远程连接"
    case transfer = "文件同步"
    case container = "管理容器"
    case service = "维护服务"
    case database = "数据库操作"
    case network = "网络请求"

    static let visitDuration: TimeInterval = 14

    static func tool(_ name: String) -> Self? {
        let key = name.lowercased().replacingOccurrences(of: "-", with: "_")
        let tool = key.components(separatedBy: "__").last ?? key
        switch tool {
        case "deploy", "deploy_site", "deploy_project", "create_deployment", "deploy_to_production",
             "deploy_service", "publish_site", "deploy_firebase", "deploy_app", "deploy_preview",
             "deploy_function", "deploy_edge_function", "deploy_to_vercel", "redeploy": return .deployment
        case "ssh", "ssh_exec", "ssh_execute", "ssh_execute_command", "execute_remote_command": return .remote
        case "scp", "sftp", "rsync", "upload_to_server", "download_from_server": return .transfer
        case "restart_dev_server", "restart_service", "restart_server", "start_server", "stop_server",
             "get_server_logs", "get_deployment_logs": return .service
        case "execute_sql", "apply_migration", "query_database": return .database
        case "http_request", "check_health", "health_check": return .network
        default:
            if tool.hasPrefix("docker_") || tool.hasPrefix("kubectl_") { return .container }
            return nil
        }
    }

    /// 借用已有事件的字节，只取第一段程序名。未知程序不再向后匹配文本。
    static func executable(_ bytes: UnsafeRawBufferPointer) -> Self? {
        let head = bytes.prefix(128).drop { $0 == 32 || $0 == 9 || $0 == 34 || $0 == 39 }
        let token = head.prefix { $0 > 32 && $0 != 34 && $0 != 39 && $0 != 92 && $0 != 59 }
        guard !token.isEmpty, token.count < 128 else { return nil }
        let start = token.lastIndex(of: 47).map { $0 + 1 } ?? token.startIndex
        let program = String(decoding: token[start...], as: UTF8.self)
        switch program {
        case "ssh", "mosh", "sshfs": return .remote
        case "sftp", "scp", "rsync", "rclone": return .transfer
        case "docker", "docker-compose", "podman", "nerdctl", "kubectl", "helm", "k3s": return .container
        case "systemctl", "service", "launchctl", "journalctl", "pm2", "supervisorctl", "nginx",
             "caddy", "ansible", "ansible-playbook", "terraform": return .service
        case "deploy", "deploy.sh", "vercel", "wrangler", "flyctl": return .deployment
        case "psql", "pg_dump", "pg_restore", "mysql", "mysqldump", "redis-cli", "mongosh": return .database
        case "curl", "wget", "ping", "ping6", "dig", "nslookup", "traceroute": return .network
        default: return nil
        }
    }

    // Antigravity 2.43 的通用步骤在现有 metadata 内提供 ChatToolCall。忽略正文、输出和 step_payload。
    static func antigravity(_ type: Int64, metadata: UnsafeRawBufferPointer) -> Self? {
        switch type {
        case 110: return .service
        case 111: return .deployment
        case 21, 38, 112, 132: break
        default: return nil
        }
        guard let message = try? ProtobufMessage(metadata),
              let call = (try? message.message(29)) ?? (try? message.message(4)),
              let name = call.last(2, wire: .lengthDelimited)?.payload, name.count < 128 else { return nil }
        let identifier = String(decoding: name, as: UTF8.self)
        guard identifier == "run_command" || identifier == "shell_exec" else { return tool(identifier) }
        guard let raw = call.last(3, wire: .lengthDelimited)?.payload, raw.count <= 8192 else { return nil }
        var fields = JSONScanner(raw)
        do {
            try fields.beginObject()
            while let key = try fields.nextMember() {
                if fields.key(key, is: "CommandLine") || fields.key(key, is: "command") {
                    return try fields.withRawText { $0.first == 34 ? executable($0) : nil }
                }
                try fields.skipValue()
            }
        } catch { return nil }
        return nil
    }
}
