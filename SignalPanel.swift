import AppKit
import SwiftUI

// Created only while a detail panel is open. Reuse the current card readings.
@MainActor final class SignalDetail: ObservableObject {
    let card:Card
    let mode:SignalMode
    let showCPU:()->Void
    let ignore:(CPUIncident.Key?)->Void
    init(card:Card,mode:SignalMode,showCPU:@escaping ()->Void,ignore:@escaping (CPUIncident.Key?)->Void) {
        self.card=card;self.mode=mode;self.showCPU=showCPU;self.ignore=ignore
    }
    func refresh() {objectWillChange.send()}
}

struct SignalView:View {
    @ObservedObject var detail:SignalDetail
    let close:()->Void
    private var card:Card {detail.card}
    private var first:Color {Color(nsColor:card.palette.cpu)}
    private var second:Color {Color(nsColor:card.palette.memory)}
    private var muted:Color { Color(nsColor:card.sub) }
    private var warning:Color {Color(nsColor:card.paint(0xae1e2b,0xff9998))}
    private func line(_ label:String,_ value:String,_ color:Color)->some View {
        HStack(spacing:8) {
            Text(label).lineLimit(1).truncationMode(.middle)
            Spacer(minLength:0)
            Text(value).font(.system(size:14,weight:.bold,design:.monospaced)).foregroundStyle(color)
                .fixedSize()
        }.font(.system(size:13,weight:.medium))
    }
    private func plot(_ values:[Double?],_ tint:Color)->some View {
        let scale=max(0.0001,values.compactMap{$0}.max() ?? 0)
        let pixel=card.skin == .terminal
        return Canvas { ctx,size in
            let dx=size.width/30
            var lit=Path(),dim=Path()
            let rows=pixel ? 6:1
            let dy=size.height/CGFloat(rows)
            for i in 0..<30 {
                let j=values.count-30+i
                let value=j<0 ? nil:values[j]
                for row in 0..<rows {
                    let h=dy-(pixel ? 1.5:0)
                    let r=CGRect(x:CGFloat(i)*dx,y:size.height-CGFloat(row)*dy-h,width:dx-2,height:h)
                    dim.addRect(r)
                    if let value {
                        let fraction=max(0,min(1,value/scale*Double(rows)-Double(row)))
                        if fraction>0 {
                            let used=pixel ? h:h*fraction
                            lit.addRect(CGRect(x:r.minX,y:r.maxY-used,width:r.width,height:used))
                        }
                    }
                }
            }
            ctx.fill(dim,with:.color(tint.opacity(0.11)))
            ctx.fill(lit,with:.color(tint))
        }.frame(height:32).accessibilityHidden(true)
    }
    private func note(_ text:String)->some View {
        Text(text).font(.system(size:12)).foregroundStyle(muted).lineLimit(3)
            .fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
    }
    private func action(_ title:String,click:@escaping ()->Void)->some View {
        Button(action:click) {
            Text(title).font(.system(size:13,weight:.medium)).frame(maxWidth:.infinity,minHeight:30)
                .background(Color.primary.opacity(0.08),in:RoundedRectangle(cornerRadius:7))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    @ViewBuilder private var content:some View {
        let r=card.data.latest
        let recent=card.data.history.suffix(30)
        switch detail.mode {
        case .network:
            line("↓ 下载",Traffic.text(r.traffic.down),first)
            plot(recent.map{$0.traffic.down},first)
            line("↑ 上传",Traffic.text(r.traffic.up),second)
            plot(recent.map{$0.traffic.up},second)
            note(r.traffic.link+" · 最近最多 30 次采样，上传和下载分别按峰值缩放。仅统计物理网卡，不叠加代理和 VPN 流量。")
        case .power:
            let p=r.power
            line(p.label+"功率",Energy.text(p.watts),second)
            plot(recent.map{$0.power.label==p.label ? $0.power.watts:nil},second)
            line("电池 · "+p.state,p.level,first)
            if let w=p.batteryW {
                line(w>0 ? "电池充入":w<0 ? "电池放出":"电池净功率",Energy.text(w),second)
            } else {line("电池净功率","—",muted)}
            if let eta=p.estimate {line("系统估计",eta,first)}
            else if p.mode == .charging || p.mode == .battery {line("系统估计","暂无时间",muted)}
            note(p.systemW != nil ? "整机功率来自硬件估算。满电接电源时，电池净功率可以为零，电脑仍会耗电。":"此设备未提供整机功率。能读到电压和电流时，显示电池充放电功率。")
        case .watch:
            let w=card.watch
            if let hit=card.incident {
                line(hit.name,cpuShare(hit.share),warning)
                note("进程号 \(hit.key.pid) · 已持续 \(hit.duration/60) 分 \(hit.duration%60) 秒"+(w.incidents.count>1 ? " · 当前显示未忽略项中占用最高的进程":""))
                plot(hit.values.map{Optional($0)},warning)
            } else {
                line(card.watchText,w.monitoring ? "\(w.readable) 项":"",first)
                note(w.monitoring ? "每约 10 秒检查一次有读取权限的进程。短时峰值不会触发提醒。":"可在卡片右键菜单中开启「持续高占用提醒」。")
            }
            note("单个进程连续 3 分钟，每段平均都超过整机 CPU 的 20% 时提醒。只提示，不自动退出应用。")
            HStack(spacing:8) {
                action("查看 CPU 排行",click:detail.showCPU)
                if let key=card.incident?.key {
                    action("忽略本次提醒"){detail.ignore(key)}
                } else if card.hasIgnored {
                    action("恢复提醒"){detail.ignore(nil)}
                }
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:8) {
                Rectangle().fill(detail.mode == .watch && card.incident != nil ? warning:detail.mode == .power ? second:first)
                    .frame(width:8,height:8)
                Text(detail.mode.rawValue).font(.system(size:15,weight:.bold))
                Spacer()
                Button(action:close) {
                    Image(systemName:"xmark").font(.system(size:11,weight:.bold))
                        .frame(width:24,height:24).background(Color.primary.opacity(0.08),in:Circle())
                }.buttonStyle(.plain).accessibilityLabel("收起详情")
            }
            content
            Spacer(minLength:0)
        }
        .padding(16)
        .foregroundStyle(Color(nsColor:card.ink))
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(LinearGradient(colors:[Color(nsColor:card.palette.top),Color(nsColor:card.palette.bottom)],
                                   startPoint:.topLeading,endPoint:.bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius:15))
        .overlay(RoundedRectangle(cornerRadius:15).stroke(Color.primary.opacity(0.14)))
    }
}
