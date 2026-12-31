import Pier06Core

extension DaylightMode {
    var localizedTitle: String {
        switch self {
        case .automatic: return L("light.automatic")
        case .city: return L("light.city")
        case .fixed: return L("light.fixed")
        }
    }
}

extension QuotaMode {
    var localizedTitle: String {
        switch self {
        case .smart: return L("mode.smart")
        case .all: return L("mode.all")
        case .custom: return L("mode.custom")
        }
    }
}

extension MemberFilter {
    var localizedTitle: String {
        switch self {
        case .all: return L("filter.all")
        case .main: return L("filter.main")
        case .collaboration: return L("filter.collaboration")
        case .waiting: return L("filter.waiting")
        case .failure: return L("filter.failure")
        }
    }

    var signTitle: String {
        switch self {
        case .all: return localizedTitle
        case .main: return L("sign.main")
        case .collaboration: return L("sign.collaboration")
        case .waiting: return L("sign.waiting")
        case .failure: return L("sign.failure")
        }
    }
}

extension Feed {
    var localizedTitle: String {
        switch self {
        case .ready: return L("feed.ready")
        case .direct: return L("feed.direct")
        case .missing: return L("feed.missing")
        case .unavailable: return L("feed.unavailable")
        case .incompatible: return L("feed.incompatible")
        }
    }
}

extension Phase {
    var localizedTitle: String {
        switch self {
        case .busy: return L("phase.busy")
        case .waiting: return L("phase.waiting")
        case .done: return L("phase.done")
        case .failed: return L("phase.failed")
        case .stopped: return L("phase.stopped")
        case .idle: return L("phase.idle")
        case .unknown: return L("phase.unknown")
        }
    }
}

extension Platform {
    var localizedName: String { self == .qwen ? L("client.qwen") : displayName }

    var localizedLabel: String {
        switch self {
        case .qwen: return localizedName + " Go"
        case .claude: return L("client.claude")
        default: return label
        }
    }
}

extension Source {
    var localizedName: String {
        switch self {
        case .app: return L("client.desktop")
        case .qwen: return platform.localizedName
        default: return rawValue
        }
    }
}

extension Agent {
    // 动作原值也用于选取动画和场地，只在显示时翻译。
    var localizedAction: String {
        switch phase {
        case .waiting: return L("action.confirm")
        case .idle: return L("action.rest")
        case .busy where !action.isEmpty: break
        default: return phase.localizedTitle
        }
        switch action {
        case "部署": return L("action.deploy")
        case "远程连接": return L("action.remote")
        case "文件同步": return L("action.sync")
        case "管理容器": return L("action.container")
        case "维护服务": return L("action.service")
        case "数据库操作": return L("action.database")
        case "网络请求": return L("action.network")
        case "查看文件": return L("action.read")
        case "生成回复": return L("action.generate")
        case "执行命令": return L("action.command")
        case "协作": return L("action.collaborate")
        case "调用工具": return L("action.tool")
        case "编辑文件": return L("action.edit")
        case "搜索资料": return L("action.search")
        case "查看图片": return L("action.viewImage")
        case "生成图片": return L("action.makeImage")
        case "回复消息": return L("action.reply")
        case "等待定时唤醒": return L("action.scheduled")
        case "整理上下文": return L("action.context")
        case "思考": return L("action.think")
        case "运行测试": return L("action.test")
        case "审查代码": return L("action.review")
        case "编写代码": return L("action.code")
        case "检查参数": return L("action.check")
        default: return action
        }
    }
}
