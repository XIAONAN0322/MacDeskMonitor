import Foundation

func physicalShare(_ bytes:UInt64?) -> String {
    guard let bytes else {return "—"}
    if bytes==0 {return "0%"}
    let pct=100*Double(bytes)/Double(ProcessInfo.processInfo.physicalMemory)
    return pct<0.1 ? "<0.1%" : String(format:"%.1f%%",pct)
}

struct ServiceLabel {
    let title:String
    let subtitle:String
    let symbol:String
    let explanation:String

    init(_ title:String,_ subtitle:String,_ symbol:String,_ explanation:String) {
        self.title=title
        self.subtitle=subtitle
        self.symbol=symbol
        self.explanation=explanation
    }
    static func isWebContent(_ p:ProcessMemory) -> Bool {
        p.name=="com.apple.WebKit.WebContent" &&
        p.executable.contains("/System/Library/Frameworks/WebKit.framework/")
    }
    static func describe(_ p:ProcessMemory) -> Self {
        if isWebContent(p) {
            return Self("网页内容","浏览器或应用内的网页","globe",
                        "Safari 和其他应用都可能用 WebKit 显示网页。多条记录很常见，无法仅凭进程名确定具体网页。需要减少占用时，可先关掉不用的网页或应用内页面。")
        }
        if p.executable.hasPrefix("/System/") || p.executable.hasPrefix("/usr/libexec/") || p.executable.hasPrefix("/usr/sbin/") || p.executable=="/sbin/launchd" {
            switch p.name {
            case "mds","mds_stores","mdworker","mdworker_shared":
                return Self("聚焦搜索索引","整理文件以便搜索","magnifyingglass",
                            "macOS 会在文件变化时更新搜索索引，多个任务可以同时运行。通常等它完成即可。")
            case "coreaudiod":
                return Self("系统音频","管理声音输入和输出","speaker.wave.2","播放音视频、通话或切换音频设备时会用到这个服务。")
            case "launchd":
                return Self("系统服务管理","负责启动和管理进程","gearshape.2","这是 macOS 的核心服务。请保留运行。")
            case "logd":
                return Self("系统日志","收集运行记录","doc.text","协助系统记录运行情况，便于排查问题。")
            case "corebrightnessd":
                return Self("显示亮度","管理屏幕亮度","sun.max","系统用它处理显示器亮度的调节。")
            case "powerd":
                return Self("电源管理","协调睡眠和唤醒","battery.100","系统用它管理电源和睡眠状态。")
            default:break
            }
        }
        if p.executable.hasPrefix("/System/") {
            switch p.name {
            case "WallpaperImageExtension":
                return Self("系统壁纸","显示桌面背景图片","photo",
                            "这是 macOS 用来显示图片壁纸的组件。即使没有打开应用窗口，它也可能运行，一般无需处理。")
            case "RAQLThumbnailExtension":
                return Self("3D 文件缩略图","为模型文件生成小预览图","cube",
                            "这是系统的快速查看组件，为 USDZ、Reality 等 3D 文件生成缩略图。通常无需手动处理。")
            case "Siri AI","Siri","assistantd":
                return Self("Siri 助手","系统助理服务","waveform","这是系统助理的后台组件。仅凭内存用量无法判断它当前在处理什么任务。")
            case "loginwindow":
                return Self("登录与注销","管理当前登录会话","person.crop.circle","macOS 使用它管理用户登录和注销。请保留运行。")
            case "iconservicesagent","iconservicesd":
                return Self("图标服务","为文件和应用准备图标","square.grid.2x2","系统用它提供文件和应用的图标，浏览文件时可能会用到。")
            case "com.apple.WebKit.GPU":
                return Self("网页图形处理","处理网页中的图像和视频","photo.on.rectangle","这是 WebKit 的图形处理组件，可供多个网页使用。需要减少占用时，可关闭不用的媒体页面。")
            case "com.apple.WebKit.Networking":
                return Self("网页网络服务","帮助网页加载数据","network","WebKit 用它处理网页请求和缓存。多个网页可以共用。")
            case "Dock":return Self("程序坞","显示应用栏和窗口","dock.rectangle","这是 macOS 程序坞的系统进程。")
            case "ControlCenter":return Self("控制中心","菜单栏快捷控制","switch.2","用于显示和操作系统控制中心里的各类开关。")
            case "NotificationCenter":return Self("通知中心","显示通知和小组件","bell","用于显示通知和通知中心里的小组件。")
            case "WindowManager":return Self("窗口管理","管理桌面和窗口","macwindow","帮助系统管理窗口布局。请保留运行。")
            case "WindowServer":return Self("窗口绘制","合成并显示屏幕画面","macwindow","负责把各个窗口合成屏幕画面。拖动窗口、播放视频和使用多台显示器时，占用可能上升。")
            case "Appearance":return Self("外观设置","系统外观选项","circle.lefthalf.filled","这是 macOS 的外观设置组件。")
            case "KeyboardSettings":return Self("键盘设置","系统键盘选项","keyboard","这是 macOS 的键盘设置组件。")
            case "SCIM_Extension":return Self("中文输入法","处理中文输入","keyboard","系统中文输入法使用的扩展。")
            case "VTDecoderXPCService":return Self("视频解码","处理播放中的视频","film","多个应用可能会使用这个系统视频服务，不能据此确定具体视频。")
            case "MTLCompilerService":return Self("图形编译服务","为图形绘制做准备","cpu","系统用它准备 Metal 图形程序，常见于需要图形处理的应用。")
            default:break
            }
        }
        if let firstApp=p.executable.split(separator:"/").first(where:{$0.hasSuffix(".app")}) {
            let owner=String(firstApp.dropLast(4))
            if owner=="网易千千壁纸" || owner=="WallpaperMachine" || owner=="Unsplash Wallpapers" {
                return Self(owner,p.name==owner ? "壁纸应用后台服务":"动态壁纸辅助组件","photo.on.rectangle",
                            "它来自「"+owner+"」的应用包，用于桌面壁纸。若暂时不需要，可在对应应用里暂停壁纸或退出应用。")
            }
            return Self(owner,"应用后台组件","app.dashed",
                        "这个进程位于「"+owner+"」的应用包内。具体任务无法确认，如需关闭，请使用对应应用的退出菜单。")
        }
        if p.executable.hasPrefix("/System/") || p.executable.hasPrefix("/usr/libexec/") {
            return Self(p.name,"系统后台服务","gearshape","程序位于系统目录中。具体任务暂未识别，保留原名方便在活动监视器中查找。")
        }
        return Self(p.name,"后台进程 · 来源待确认","gearshape.2","暂时无法可靠判断它属于哪一个应用。可以在活动监视器里按下方的进程号查找。")
    }
}
