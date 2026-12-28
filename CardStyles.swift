import AppKit

extension TemperatureBand {
    // The blade's CPU label is printed on yellow in both appearances.
    private static let onDark = [0x74f1a3,0xffe169,0xffa561,0xff808c].map { NSColor(rgb:$0) }
    private static let onLight = [0x006b39,0x806000,0xaa4000,0xb51330].map { NSColor(rgb:$0) }
    func ink(dark: Bool) -> NSColor { (dark ? Self.onDark : Self.onLight)[rawValue] }
}

enum CardSkin:Int, CaseIterable {
    // Never reuse a saved ID after retiring a design.
    case classic = 0, sunset = 1, dials = 2, terminal = 3, paper = 4
    case racing = 8, blade = 12, needle = 13, turbine = 14, peak = 15

    var usesRows:Bool { self == .paper || self == .racing || self == .peak }

    var title:String {
        switch self {
        case .classic: return "经典"
        case .sunset: return "晚霞"
        case .dials: return "双表盘"
        case .terminal: return "像素终端"
        case .paper: return "纸墨"
        case .racing: return "竞速"
        case .blade: return "刀锋"
        case .needle: return "指针表"
        case .turbine: return "涡轮"
        case .peak: return "峰值表"
        }
    }
    var icon:String {
        switch self {
        case .classic: return "waveform.path.ecg"
        case .sunset: return "sunset.fill"
        case .dials: return "gauge.with.dots.needle.50percent"
        case .terminal: return "terminal"
        case .paper: return "textformat"
        case .racing: return "flag.checkered"
        case .blade: return "bolt.fill"
        case .needle: return "gauge.with.dots.needle.67percent"
        case .turbine: return "fanblades.fill"
        case .peak: return "chart.bar.fill"
        }
    }
    func advanced(by step:Int)->Self {
        let n=Self.allCases.count
        let index=Self.allCases.firstIndex(of:self) ?? 0
        return Self.allCases[(index+step%n+n)%n]
    }
    struct Palette {
        let top, bottom, cpu, memory:NSColor
        init(_ a:Int,_ b:Int,_ c:Int,_ d:Int) {
            top=NSColor(rgb:a); bottom=NSColor(rgb:b)
            cpu=NSColor(rgb:c); memory=NSColor(rgb:d)
        }
    }
    private static let colors=Dictionary(uniqueKeysWithValues:allCases.map {
        ($0, ($0.makePalette(dark:false), $0.makePalette(dark:true)))
    })
    func palette(dark:Bool)->Palette {
        guard let pair=Self.colors[self] else {return makePalette(dark:dark)}
        return dark ? pair.1 : pair.0
    }
    private func makePalette(dark:Bool)->Palette {
        switch self {
        case .classic: return dark ? .init(0x202932,0x161724,0x54e3ba,0xb1a5ff) : .init(0xf8fbfe,0xf3f5fc,0x00775d,0x5242bf)
        case .sunset: return dark ? .init(0x452441,0x242447,0xffbd91,0xfab4da) : .init(0xffecdc,0xf0e7ff,0xa93c16,0x98356a)
        case .dials: return dark ? .init(0x112336,0x081322,0x69d6ff,0xffab66) : .init(0xf6faff,0xe1edfa,0x0062a0,0xa84203)
        case .terminal: return dark ? .init(0x101e1d,0x071412,0x8cfba0,0xffd17a) : .init(0xf0fae9,0xe3f0dc,0x006632,0x824800)
        case .racing: return dark ? .init(0x1d2024,0x0e1013,0xd2ff45,0xff7c68) : .init(0xf6f7f8,0xe1e5e9,0x425e00,0xb21d14)
        case .blade: return dark ? .init(0x202329,0x121417,0xffd340,0xf5f6f7) : .init(0xfff7df,0xf6f3ea,0x8e4800,0x20242e)
        case .needle: return dark ? .init(0x22282b,0x11171a,0xffb361,0x9fe7ca) : .init(0xfff8eb,0xefe9da,0x994613,0x106348)
        case .turbine: return dark ? .init(0x1e2630,0x0e131c,0x74dfff,0xff9154) : .init(0xf7fafc,0xe3e9f1,0x005f9e,0x9d3a04)
        case .peak: return dark ? .init(0x19221f,0x0c1213,0x7bf7ae,0xffcc73) : .init(0xf6fbf5,0xe6eee9,0x00643c,0x904300)
        case .paper: return dark ? .init(0x2a2928,0x222121,0xf6f1e6,0xf6f1e6) : .init(0xfffcf4,0xf7f2e7,0x292521,0x292521)
        }
    }
}

// A trackpad swipe can deliver dozens of changes and a long momentum tail.
// Consume one step per gesture. Traditional wheels don't supply gesture phases.
struct StyleScroll {
    private var distance:CGFloat=0
    private var consumed=false
    private var previous:TimeInterval = -1
    private var lastStep:TimeInterval = -1
    mutating func step(x:CGFloat,y:CGFloat,precise:Bool,phase:NSEvent.Phase,time:TimeInterval)->Int? {
        if phase.contains(.began) || phase.contains(.cancelled) || phase.contains(.ended)
            || (phase.isEmpty && time-previous>0.22) {
            distance=0
            consumed=false
        }
        previous=time
        guard !phase.contains(.cancelled),!phase.contains(.ended),abs(y)>abs(x) else {return nil}
        if phase.isEmpty && !precise {
            guard time-lastStep>0.18 else {return nil}
        } else {
            guard !consumed else {return nil}
            distance+=y
            guard abs(distance)>=12 else {return nil}
            consumed=true
        }
        lastStep=time
        return y<0 ? 1:-1
    }
}

extension Card {
    var narrow:Bool {layout == .narrow}
    var palette:CardSkin.Palette {skin.palette(dark:dark)}
    var bottomLine:CGFloat {narrow ? 108:88}
    func value(_ cpu:Bool)->Double? {cpu ? data.latest.cpu:data.latest.memFraction}
    func label(_ cpu:Bool)->String {cpu ? "CPU":"内存"}
    func health(_ cpu:Bool)->String {
        cpu ? data.latest.heatLabel : "压力"+data.latest.pressure.text
    }
    // Anchor the two runs together so every skin keeps its original alignment.
    func drawHealth(_ cpu:Bool, _ x:CGFloat, _ y:CGFloat, _ font:NSFont, _ status:NSColor,
                    right:Bool=false, center:Bool=false) {
        let r=data.latest
        guard cpu,let t=r.temperature else {
            let label=health(cpu)
            let half=center ? (label as NSString).size(withAttributes:[.font:font]).width/2:0
            text(label,x-half,y,font,status,right:right)
            return
        }
        let digits=t.averageText
        let units=(digits as NSString).size(withAttributes:[.font:font])
        let state=(" "+r.heatText as NSString).size(withAttributes:[.font:font]).width
        let blade=skin == .blade
        let gap:CGFloat=blade ? 2:0
        let width=units.width+gap+state
        let start=x-(right ? width : (center ? width/2 : 0))
        if blade {
            fill(.init(x:start-2,y:y-0.5,width:units.width+4,height:units.height+1),NSColor(rgb:0x181b20),3)
        }
        text(digits,start,y,font,t.averageBand.ink(dark:dark || blade))
        text(" "+r.heatText,start+units.width+gap,y,font,status)
    }
    func statusColor(_ cpu:Bool,normal:NSColor)->NSColor {
        if cpu {return data.latest.heat == .nominal ? normal:thermalColor}
        return data.latest.pressure == .normal ? normal:accent
    }
    func percentage(_ cpu:Bool)->String {
        let v=value(cpu)
        return percentValue(v)+(v == nil ? "":"%")
    }
    func fit(_ string:String,_ box:NSRect,_ font:NSFont,_ color:NSColor,center:Bool=false) {
        let w=(string as NSString).size(withAttributes:[.font:font]).width
        let scaled=w>box.width ? font.withSize(font.pointSize*box.width/w):font
        let size=(string as NSString).size(withAttributes:[.font:scaled])
        text(string,center ? box.midX-size.width/2:box.minX,box.midY-size.height/2,scaled,color)
    }
    func stroke(_ path:NSBezierPath,_ color:NSColor,_ width:CGFloat=1) {
        path.lineWidth=width
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }
    func level(_ rect:NSRect, color:NSColor, radius:CGFloat, ticks:Int=0) {
        fill(rect,track,radius)
        guard let percent=value(false) else {return}
        let w=rect.width*percent
        if w>0 {fill(.init(x:rect.minX,y:rect.minY,width:w,height:rect.height),color,min(radius,w/2))}
        if ticks>1 {
            for i in 1..<ticks {
                let x=rect.minX+CGFloat(i)*rect.width/CGFloat(ticks)
                fill(.init(x:x,y:rect.minY,width:1,height:rect.height),palette.bottom.withAlphaComponent(0.7))
            }
        }
    }
    func drawStyle() {
        let colors=palette
        let radius:CGFloat=skin == .terminal ? 10:16
        let edge=NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:radius,yRadius:radius)
        NSGraphicsContext.saveGraphicsState()
        edge.addClip()
        NSGradient(starting:colors.top,ending:colors.bottom)?.draw(in:bounds,angle:30)
        if signals {drawSignals()} else { switch skin {
        case .sunset: sunset()
        case .dials: dials()
        case .terminal: terminal()
        case .paper: paper()
        case .racing: racing()
        case .blade: blade()
        case .needle: needle()
        case .turbine: turbine()
        case .peak: peak()
        case .classic: break
        }}
        NSGraphicsContext.restoreGraphicsState()
        stroke(edge,ink.withAlphaComponent(dark ? 0.17:0.14))
    }
    func pairRects()->[NSRect] {
        narrow ? [.init(x:12,y:10,width:112,height:44),.init(x:12,y:61,width:112,height:44)]
               : [.init(x:13,y:11,width:96,height:68),.init(x:135,y:11,width:96,height:68)]
    }

    // The distant ridges and sun sit behind the plots and never encode data.
    func sunsetSky() {
        let w=bounds.width
        let horizon=bottomLine
        let center=NSPoint(x:w*(narrow ? 0.84:0.50),y:horizon-(narrow ? 6:11))
        let haze=NSGradient(colors:[paint(0xffb574,0xe48468),paint(0xffbecb,0x9c476c).withAlphaComponent(0.54),
                                     palette.bottom.withAlphaComponent(0)])!
        haze.draw(fromCenter:center,radius:0,toCenter:center,radius:w*0.48,options:[])
        let sun:CGFloat=narrow ? 9:14
        fill(.init(x:center.x-sun,y:center.y-sun,width:2*sun,height:2*sun),paint(0xfff8df,0xffdcaa),sun)
        for (x,y,r):(CGFloat,CGFloat,CGFloat) in [(0.47,0.20,1),(0.39,0.40,0.8),(0.51,0.48,1.3),(0.91,0.4,1),(0.41,0.58,0.6)] {
            if narrow && r<1.2 {continue}
            let a=w*x,b=horizon*y
            let glow=paint(0xffffff,0xffe4c3).withAlphaComponent(narrow ? 0.35:0.75)
            fill(.init(x:a-r,y:b-r,width:r*2,height:r*2),glow,r)
            if r>1 {
                fill(.init(x:a-3,y:b-0.4,width:6,height:0.8),glow,0.4)
                fill(.init(x:a-0.4,y:b-3,width:0.8,height:6),glow,0.4)
            }
        }
        func ridge(_ offsets:[CGFloat],_ color:NSColor) {
            let path=NSBezierPath()
            path.move(to:.init(x:0,y:bounds.height))
            for (i,h) in offsets.enumerated() {
                path.line(to:.init(x:w*CGFloat(i)/CGFloat(offsets.count-1),y:horizon+h*(narrow ? 0.53:1)))
            }
            path.line(to:.init(x:w,y:bounds.height))
            path.close()
            color.setFill()
            path.fill()
        }
        ridge([-21,-15,-13,-7,-11,-4,-9,-12,-9,-14,-18,-13,-17],paint(0xf3c5cd,0x964f76))
        ridge([-11,-9,-12,-10,-6,-4,-2,-6,-3,-7,-10,-6,-15],paint(0xe5c1de,0x573562))
        ridge([-8,-4,-3,-6,-2,0,-1,0,-2,-5,-5,-10,-8],paint(0xe9dcf3,0x2c254b))
    }
    private func sunset() {
        sunsetSky()
        for (i,box) in pairRects().enumerated() {
            let cpu=i==0, x=box.minX, y=box.minY
            let color=cpu ? palette.cpu:palette.memory
            text(label(cpu),x,y,.systemFont(ofSize:12,weight:.bold),ink)
            let state=health(cpu)
            let font=NSFont.systemFont(ofSize:10,weight:.semibold)
            let width=(state as NSString).size(withAttributes:[.font:font]).width+10
            fill(.init(x:box.maxX-width,y:y-0.5,width:width,height:15),ink.withAlphaComponent(0.09),7.5)
            drawHealth(cpu,box.maxX-5,y+0.5,font,statusColor(cpu,normal:ink.withAlphaComponent(0.88)),right:true)
            let size:CGFloat=narrow ? 23:30
            let fontBase=NSFont.systemFont(ofSize:size,weight:.bold)
            let round=NSFont(descriptor:fontBase.fontDescriptor.withDesign(.rounded) ?? fontBase.fontDescriptor,size:size) ?? fontBase
            fit(percentage(cpu),.init(x:x-1,y:y+15,width:narrow ? 57:92,height:narrow ? 28:36),round,ink)
            let chart=narrow ? NSRect(x:x+63,y:y+20,width:48,height:14)
                             : NSRect(x:x+1,y:y+49,width:box.width-3,height:13)
            if cpu {graph(chart,color:paint(0x9c3410,0xffd2a7),grid:false)}
            else {level(chart.insetBy(dx:0,dy:4),color:color,radius:2.5)}
        }
    }

    private func dials() {
        if !narrow {fill(.init(x:122,y:16,width:0.6,height:56),rule)}
        for cpu in [true,false] {
            let center=narrow ? NSPoint(x:29,y:cpu ? 30:81):NSPoint(x:cpu ? 61:183,y:49)
            let radius:CGFloat=narrow ? 20:34
            let color=cpu ? palette.cpu:palette.memory
            let start:CGFloat=narrow ? 125:145, sweep:CGFloat=540-2*start
            func point(_ fraction:CGFloat,_ length:CGFloat)->NSPoint {
                let theta=(start+sweep*fraction)*CGFloat.pi/180
                return .init(x:center.x+cos(theta)*length,y:center.y+sin(theta)*length)
            }
            func arc(_ part:CGFloat,_ tint:NSColor) {
                let path=NSBezierPath()
                path.appendArc(withCenter:center,radius:radius,startAngle:start,endAngle:start+part*sweep,clockwise:false)
                stroke(path,tint,narrow ? 3.5:5)
            }
            arc(1,track)
            if let fraction=value(cpu),fraction>0 {arc(fraction,color)}
            if !narrow {
                for i in 0...20 {
                    let k=CGFloat(i)/20
                    let tick=NSBezierPath()
                    tick.move(to:point(k,radius+5))
                    tick.line(to:point(k,radius+(i%5==0 ? 8:6)))
                    stroke(tick,ink.withAlphaComponent(i%5==0 ? 0.72:0.38))
                }
            }
            let number=NSFont.monospacedDigitSystemFont(ofSize:narrow ? 13:20,weight:.bold)
            fit(percentage(cpu),.init(x:center.x-radius+3,y:center.y-10,width:2*radius-6,height:20),number,ink,center:true)
            let state=statusColor(cpu,normal:ink.withAlphaComponent(0.85))
            let chart:NSRect
            if narrow {
                text(label(cpu),54,center.y-16,.systemFont(ofSize:10.5,weight:.bold),color)
                let size: CGFloat = cpu && health(cpu).count > 7 ? 8.5:9
                drawHealth(cpu,127,center.y-15,.systemFont(ofSize:size,weight:.medium),state,right:true)
                chart = .init(x:55,y:center.y+1,width:70,height:12)
            } else {
                fit(label(cpu),.init(x:center.x-25,y:22,width:50,height:14),.systemFont(ofSize:11,weight:.bold),color,center:true)
                drawHealth(cpu,center.x,70,.systemFont(ofSize:10,weight:.medium),state,center:true)
                chart = .init(x:center.x-17,y:61,width:34,height:6)
            }
            if cpu {graph(chart,color:color,grid:false,dot:false)}
            else {level(chart.insetBy(dx:0,dy:narrow ? 3:1.5),color:color,radius:1.5,ticks:8)}
        }
        fill(.init(x:12,y:bottomLine,width:bounds.width-24,height:0.65),rule)
    }

    func terminalGrid() {
        let faint=palette.cpu.withAlphaComponent(dark ? 0.04:0.055)
        for x in stride(from:6.0,to:bounds.width,by:8) {
            fill(.init(x:x,y:0,width:0.5,height:bottomLine),faint)
        }
        for y in stride(from:6.0,to:bottomLine,by:8) {
            fill(.init(x:0,y:y,width:bounds.width,height:0.5),faint)
        }
    }
    private func terminal() {
        terminalGrid()
        for (i,box) in pairRects().enumerated() {
            let cpu=i==0, color=cpu ? palette.cpu:palette.memory
            let x=box.minX, y=box.minY
            fill(.init(x:x,y:y+4,width:6,height:6),color,0.8)
            text(label(cpu),x+10,y,.monospacedSystemFont(ofSize:11,weight:.bold),ink)
            drawHealth(cpu,box.maxX,y+0.5,.systemFont(ofSize:10,weight:.medium),statusColor(cpu,normal:ink.withAlphaComponent(0.8)),right:true)
            let size:CGFloat=narrow ? 21:27
            fit(percentage(cpu),.init(x:x-1,y:y+14,width:narrow ? 54:94,height:narrow ? 27:34),
                .monospacedSystemFont(ofSize:size,weight:.bold),color)
            let rect=narrow ? NSRect(x:x+59,y:y+19,width:53,height:18)
                            : NSRect(x:x,y:y+48,width:box.width,height:19)
            let history=data.history
            let slow=cpu && history.count>=2 && history[history.count-1].date.timeIntervalSince(history[history.count-2].date)>4
            let cols=narrow ? 11:(cpu && slow ? 12:20), rows=5
            let dx=(rect.width+1)/CGFloat(cols), dy=(rect.height+1)/CGFloat(rows)
            // Each CPU column is the peak in one time bucket of the last minute.
            var levels=[Double](repeating:0,count:cpu ? cols:0)
            if cpu,let now=data.history.last?.date {
                for sample in data.history {
                    guard let v=sample.cpu else {continue}
                    let offset=Int((now.timeIntervalSince(sample.date)/60*Double(cols)).rounded(.down))
                    let index=max(0,min(cols-1,cols-1-offset))
                    levels[index]=max(levels[index],v)
                }
            }
            let filled=NSBezierPath(), empty=NSBezierPath()
            let memoryCols=(value(false) ?? 0)*Double(cols)
            for col in 0..<cols {
                let fraction=cpu ? levels[col]:memoryCols-Double(col)
                let count=Int(ceil(min(1,max(0,fraction))*Double(rows)))
                for row in 0..<rows {
                    let pixel=NSRect(x:rect.minX+CGFloat(col)*dx,y:rect.maxY-CGFloat(row+1)*dy+1,width:dx-1,height:dy-1)
                    (row<count ? filled:empty).appendRoundedRect(pixel,xRadius:0.4,yRadius:0.4)
                }
            }
            color.setFill(); filled.fill()
            color.withAlphaComponent(0.13).setFill(); empty.fill()
        }
        if !narrow {fill(.init(x:122,y:11,width:0.8,height:68),rule)}
        fill(.init(x:12,y:bottomLine,width:bounds.width-24,height:0.8),palette.cpu.withAlphaComponent(0.26))
    }

    private func paper() {
        let color=palette.cpu
        let mark=paint(0xa1331c,0xff9877)
        let w=bounds.width
        for cpu in [true,false] {
            let row=cpu ? cpuArea:memoryArea
            let y=row.midY
            let labelFont=NSFont.systemFont(ofSize:11.5,weight:.semibold)
            let status=statusColor(cpu,normal:color.withAlphaComponent(0.76))
            if narrow {
                text(label(cpu),12,y-20,labelFont,color)
                drawHealth(cpu,w-12,y-20,.systemFont(ofSize:10.5,weight:.medium),status,right:true)
            } else {
                text(label(cpu),14,y-8,labelFont,color)
                drawHealth(cpu,w-12,y-7,.systemFont(ofSize:10.5,weight:.medium),status,right:true)
            }
            let size:CGFloat=narrow ? 25:27
            let numeric=NSFont(name:"Georgia",size:size) ?? NSFont.systemFont(ofSize:size,weight:.medium)
            fit(percentage(cpu),.init(x:narrow ? 11:50,y:y+(narrow ? -8:-17),width:narrow ? 55:61,height:32),numeric,color)
            let chart=narrow ? NSRect(x:73,y:y+2,width:50,height:14)
                             : NSRect(x:118,y:y-10,width:53,height:18)
            if cpu {graph(chart,color:color,grid:false,dot:false)}
            else {
                level(chart.insetBy(dx:0,dy:(chart.height-3)/2),color:color,radius:0.5)
                if let percent=value(false) {fill(.init(x:chart.minX+percent*chart.width-1,y:chart.midY-4,width:2,height:8),mark)}
            }
        }
        fill(.init(x:12,y:cpuArea.maxY,width:w-24,height:0.5),color.withAlphaComponent(0.30))
        fill(.init(x:12,y:bottomLine,width:w-24,height:1),color.withAlphaComponent(0.72))
    }
}
