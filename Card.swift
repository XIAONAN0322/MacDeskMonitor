import AppKit
import CoreText

extension NSColor {
    convenience init(rgb: Int, alpha: CGFloat=1) {
        self.init(srgbRed: CGFloat((rgb>>16)&255)/255, green:CGFloat((rgb>>8)&255)/255, blue:CGFloat(rgb&255)/255,alpha:alpha)
    }
}
func percentValue(_ number: Double?) -> String { number.map{String(Int(($0*100).rounded()))} ?? "—" }
func gb(_ number: Double?) -> String {
    guard let number else {return "—"}
    if number==0 {return "0 GB"}
    if number<0.1 {return String(format:"%.0f MB",number*1024)}
    return String(format:"%.1f GB",number)
}

@MainActor private final class MetricButton: NSAccessibilityElement {
    var action:(()->Void)?
    override func accessibilityPerformPress() -> Bool {
        guard let action else {return false}
        action()
        return true
    }
}

@MainActor final class Card: NSView {
    enum Layout: Int, CaseIterable {
        case narrow, wide
        var dimensions: NSSize {
            self == .narrow ? NSSize(width:136,height:154) : NSSize(width:244,height:116)
        }
        var title: String { self == .narrow ? "窄版" : "横版" }
    }
    var layout = Layout.narrow {
        didSet {
            setFrameSize(layout.dimensions)
            window?.invalidateCursorRects(for:self)
            updateButtonFrames()
            needsDisplay=true
        }
    }
    let data:Metrics
    var showOptions: ((NSEvent?)->Void)?
    var changeSkin: ((Int)->Void)?
    private var scroll=StyleScroll()
    private var swipe=StyleScroll()
    private var gestureAxis:Int?
    var onFlip:(()->Void)?
    var onSignal:((SignalMode)->Void)?
    var signals=false {
        didSet {
            guard signals != oldValue else {return}
            rebuildButtons()
            needsDisplay=true
            update()
        }
    }
    var watch=WatchResult()
    private var ignored=Set<CPUIncident.Key>()
    var incident:CPUIncident? {watch.incidents.first{!ignored.contains($0.key)}}
    var hasIgnored:Bool {!ignored.isEmpty}
    var showsAlert:Bool {signals || incident != nil}
    func apply(_ result:WatchResult) {
        let old=showsAlert
        watch=result
        if !ignored.isEmpty {ignored.formIntersection(result.incidents.map(\.key))}
        if old != showsAlert {rebuildButtons()}
    }
    func ignore(_ key:CPUIncident.Key?) {
        let old=showsAlert
        if let key {if watch.incidents.contains(where:{$0.key==key}) {ignored.insert(key)}}
        else {ignored.removeAll()}
        if old != showsAlert {rebuildButtons()}
        update()
    }
    private let alertButton=MetricButton()
    private let flipButton=MetricButton()
    var skin:CardSkin = .sunset {
        didSet {
            guard oldValue != skin else {return}
            window?.invalidateCursorRects(for:self)
            updateButtonFrames()
            needsDisplay=true
        }
    }
    private let optionsButton=MetricButton()
    var openRanking: ((Ranking)->Void)?
    private let cpuButton=MetricButton()
    private let memoryButton=MetricButton()
    var openActivity: (()->Void)?
    var afterDrag: (()->Void)?
    private var symbols = [String:(CGFloat,NSColor,NSImage)]()
    private var lastFooter: String?
    var dark = true { didSet { if dark != oldValue { needsDisplay=true } } }
    private var numberFont: NSFont?
    var cpuArea:NSRect {
        if layout == .wide && skin.usesRows {return NSRect(x:3,y:3,width:bounds.width-6,height:42)}
        return layout == .narrow ? NSRect(x:3,y:3,width:bounds.width-6,height:53)
                          : NSRect(x:3,y:3,width:bounds.width/2-3,height:85)
    }
    func ranking(at point:NSPoint)->Ranking? {
        if cpuArea.contains(point) {return .cpu}
        if memoryArea.contains(point) {return .memory}
        return nil
    }
    var memoryArea:NSRect {
        if layout == .wide && skin.usesRows {return NSRect(x:3,y:45,width:bounds.width-6,height:43)}
        return layout == .narrow ? NSRect(x:3,y:56,width:bounds.width-6,height:53)
                          : NSRect(x:bounds.midX,y:3,width:bounds.width/2-3,height:85)
    }
    var menuArea:NSRect {
        NSRect(x:bounds.width-(narrow ? 32:26),y:narrow ? 130:89,width:narrow ? 32:26,height:narrow ? 24:27)
    }
    var pagerArea:NSRect {
        NSRect(x:bounds.width-(narrow ? 34:58),y:narrow ? 109:89,width:narrow ? 34:32,height:narrow ? 21:27)
    }
    var alertArea:NSRect {
        NSRect(x:3,y:bottomLine+1,width:pagerArea.minX-3,height:bounds.height-bottomLine-1)
    }
    func metricAction(_ rank:Ranking) {
        if signals {onSignal?(rank == .cpu ? .network:.power)}
        else {openRanking?(rank)}
    }
    func isDetail(_ p:NSPoint)->Bool {ranking(at:p) != nil || (showsAlert && alertArea.contains(p))}
    override var isFlipped: Bool {true}
    override var isOpaque: Bool {false}
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {true}
    override func mouseDown(with event:NSEvent) {
        let pt=convert(event.locationInWindow,from:nil)
        if menuArea.contains(pt) || event.modifierFlags.contains(.control) {showOptions?(event); return}
        let target=ranking(at:pt)
        if event.clickCount>=2 && !signals && target == .cpu {openActivity?();return}
        // A drag beginning on either chart still moves the card.
        while let next=window?.nextEvent(matching:[.leftMouseUp,.leftMouseDragged]) {
            let end=convert(next.locationInWindow,from:nil)
            if next.type == .leftMouseUp {
                if pagerArea.contains(pt),pagerArea.contains(end) {onFlip?()}
                else if showsAlert,alertArea.contains(pt),alertArea.contains(end) {onSignal?(.watch)}
                else if let target, ranking(at:end)==target {metricAction(target)}
                return
            }
            if hypot(end.x-pt.x,end.y-pt.y)>=3 {break}
        }
        window?.performDrag(with:event)
        afterDrag?()
    }
    private func rebuildButtons() {
        cpuButton.setAccessibilityLabel(signals ? "查看实时网速":"查看 CPU 占用")
        memoryButton.setAccessibilityLabel(signals ? "查看电池与功耗":"查看内存占用")
        flipButton.setAccessibilityLabel(signals ? "翻到 CPU 与内存":"翻到网速与电池")
        var children=[cpuButton,memoryButton]
        if showsAlert {children.append(alertButton)}
        setAccessibilityChildren(children+[flipButton,optionsButton])
        updateButtonFrames()
        window?.invalidateCursorRects(for:self)
    }
    private func updateButtonFrames() {
        // Accessibility uses unflipped parent coordinates.
        for (button,area) in [(cpuButton,cpuArea),(memoryButton,memoryArea),(optionsButton,menuArea),(flipButton,pagerArea),(alertButton,alertArea)] {
            button.setAccessibilityFrameInParentSpace(NSRect(x:area.minX,y:bounds.height-area.maxY,
                                                              width:area.width,height:area.height))
        }
    }
    override func scrollWheel(with event:NSEvent) {
        guard event.modifierFlags.intersection([.control,.command,.option,.shift]).isEmpty,
              event.momentumPhase.isEmpty,
              bounds.contains(convert(event.locationInWindow,from:nil)) else {return}
        if event.phase.contains(.began) || event.phase.isEmpty {gestureAxis=nil}
        if gestureAxis==nil && max(abs(event.scrollingDeltaX),abs(event.scrollingDeltaY))>0 {
            gestureAxis=abs(event.scrollingDeltaX)>abs(event.scrollingDeltaY) ? 1:0
        }
        if gestureAxis==1 {
            if swipe.step(x:event.scrollingDeltaY,y:event.scrollingDeltaX,precise:event.hasPreciseScrollingDeltas,phase:event.phase,time:event.timestamp) != nil {onFlip?()}
            return
        }
        if let step=scroll.step(x:event.scrollingDeltaX,y:event.scrollingDeltaY,
                                precise:event.hasPreciseScrollingDeltas,phase:event.phase,time:event.timestamp) {
            changeSkin?(step)
        }
    }
    override func rightMouseDown(with event:NSEvent){showOptions?(event)}
    override func resetCursorRects(){
        super.resetCursorRects()
        addCursorRect(pagerArea,cursor:.pointingHand)
        if showsAlert {addCursorRect(alertArea,cursor:.pointingHand)}
        addCursorRect(menuArea,cursor:.pointingHand)
        addCursorRect(cpuArea,cursor:.pointingHand)
        addCursorRect(memoryArea,cursor:.pointingHand)
    }
    init(_ metrics:Metrics) {
        data=metrics
        super.init(frame:NSRect(origin:.zero,size:layout.dimensions))
        if let url=Bundle.main.url(forResource:"NodeOutfit-Black",withExtension:"ttf"){
            CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
            numberFont=NSFont(name:"NodeOutfit-Black",size:26)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("本机监控")
        for (button,label) in [(cpuButton,"查看 CPU 占用"),(memoryButton,"查看内存占用"),(optionsButton,"本机监控选项"),(flipButton,"翻页"),(alertButton,"查看异常进程提醒")] {
            button.setAccessibilityParent(self)
            button.setAccessibilityRole(.button)
            button.setAccessibilityLabel(label)
            button.setAccessibilityEnabled(true)
            button.setAccessibilityElement(true)
        }
        cpuButton.action={ [weak self] in self?.metricAction(.cpu) }
        memoryButton.action={ [weak self] in self?.metricAction(.memory) }
        optionsButton.action={ [weak self] in
            DispatchQueue.main.async { [weak self] in self?.showOptions?(nil) }
        }
        flipButton.action={ [weak self] in self?.onFlip?() }
        alertButton.action={ [weak self] in self?.onSignal?(.watch) }
        rebuildButtons()
        toolTip="单击 CPU 或内存看排名，拖动调整位置，右键打开菜单。"
    }
    required init?(coder: NSCoder){fatalError()}
    func paint(_ day:Int,_ night:Int) ->NSColor { NSColor(rgb:dark ? night:day) }
    var ink:NSColor {paint(0x111923,0xf5f8fc)}
    var sub:NSColor {paint(0x506070,0xbac5d1)}
    private var teal:NSColor {paint(0x007961,0x54e3ba)}
    private var violet:NSColor {paint(0x5248c4,0xb1a5ff)}
    var rule:NSColor { ink.withAlphaComponent(dark ? 0.11:0.10) }
    var track:NSColor { ink.withAlphaComponent(dark ? 0.13:0.10) }
    var accent:NSColor {
        switch data.latest.pressure {
        case .normal: return teal
        case .warning: return paint(0x945000,0xffc86b)
        case .critical:return paint(0xb62132,0xff8687)
        case .unknown:return sub
        }
    }
    var thermalColor:NSColor {
        switch data.latest.heat {
        case .nominal: return teal
        case .fair: return paint(0x945000,0xffc86b)
        case .serious: return paint(0xb84800,0xffa05e)
        case .critical: return paint(0xb62132,0xff8687)
        @unknown default: return sub
        }
    }
    func fill(_ box:NSRect,_ color:NSColor,_ r:CGFloat=0) {
        color.setFill()
        NSBezierPath(roundedRect:box,xRadius:r,yRadius:r).fill()
    }
    @discardableResult func text(_ value:String,_ x:CGFloat,_ y:CGFloat,_ font:NSFont,_ color:NSColor,right:Bool=false) ->CGFloat {
        let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:color]
        let width=(value as NSString).size(withAttributes:attrs).width
        (value as NSString).draw(at:NSPoint(x:right ? x-width:x,y:y), withAttributes:attrs)
        return width
    }
    func sf(_ name:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor){
        let im:NSImage
        if let (scale,tint,symbol)=symbols[name], size==scale && color==tint {
            im=symbol
        } else {
            let cfg=NSImage.SymbolConfiguration(pointSize:size,weight:.medium).applying(.init(paletteColors:[color]))
            guard let symbol=NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(cfg) else {return}
            if name=="cpu" || name=="memorychip" || name=="ellipsis" { symbols[name]=(size,color,symbol) }
            im=symbol
        }
        let w=im.size.width,h=im.size.height
        im.draw(in:NSRect(x:x-w*0.5,y:y-h*0.5,width:w,height:h),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
    func graph(_ rect:NSRect, color:NSColor?=nil, grid:Bool=true, dot:Bool=true, cpu:Bool=true) {
        let teal=color ?? self.teal
        let samples=data.history
        guard let end=samples.last?.date else {return}
        let pts=samples.compactMap { r -> NSPoint? in
            guard let busy=cpu ? r.cpu:r.memFraction else {return nil}
            return NSPoint(x:rect.maxX - min(1,max(0,end.timeIntervalSince(r.date)/60))*rect.width,
                           y:rect.maxY - CGFloat(busy)*rect.height)
        }
        for k in 0...2 where grid {
            let y=rect.minY+CGFloat(k)*rect.height/2
            fill(NSRect(x:rect.minX,y:y,width:rect.width,height:0.65),ink.withAlphaComponent(k==2 ? 0.13:0.06))
        }
        guard let start=pts.first,let last=pts.last else {return}
        let line=NSBezierPath()
        line.move(to:start)
        for p in pts.dropFirst(){line.line(to:p)}
        if let area=line.copy() as? NSBezierPath {
            area.line(to:.init(x:last.x,y:rect.maxY))
            area.line(to:.init(x:start.x,y:rect.maxY))
            area.close()
            NSGraphicsContext.saveGraphicsState()
            area.addClip()
            NSGradient(starting:teal.withAlphaComponent(0.4),ending:teal.withAlphaComponent(0.025))?.draw(in:rect,angle:90)
            NSGraphicsContext.restoreGraphicsState()
        }
        line.lineWidth=1.8; line.lineJoinStyle = .round; line.lineCapStyle = .round
        teal.setStroke(); line.stroke()
        guard dot else {return}
        fill(.init(x:last.x-4,y:last.y-4,width:8,height:8),teal.withAlphaComponent(0.19),4)
        fill(.init(x:last.x-2,y:last.y-2,width:4,height:4),teal,2)
    }
    private func memoryBar(_ rect:NSRect, _ fraction:Double?) {
        let count=layout == .narrow ? 14:24
        let gap:CGFloat=1.5
        let step=(rect.width+gap)/CGFloat(count)
        let radius=(step-gap)/2
        for i in 0..<count {
            let portion=min(1,max(0,CGFloat(fraction ?? 0)*CGFloat(count)-CGFloat(i)))
            let box=NSRect(x:rect.minX+CGFloat(i)*step,y:rect.minY,width:step-gap,height:rect.height)
            fill(box,track,radius)
            if portion>0 {
                let h=portion*box.height
                fill(.init(x:box.minX,y:box.maxY-h,width:box.width,height:h),violet,min(radius,h/2))
            }
        }
    }
    private func metric(_ cpu:Bool, x:CGFloat, y:CGFloat, width:CGFloat) {
        let r=data.latest
        let narrow=layout == .narrow
        let tint=cpu ? teal:violet
        let value=cpu ? r.cpu:r.memFraction
        let health=self.health(cpu)
        let color=cpu ? thermalColor:accent
        sf(cpu ? "cpu":"memorychip",x+6.5,y+7,12,tint)
        text(cpu ? "CPU":"内存",x+17,y-0.5,.systemFont(ofSize:12,weight:.semibold),ink)
        let statusSize: CGFloat = cpu && !narrow && health.count > 7 ? 9.5:10.5
        drawHealth(cpu,x+width,y+0.5,.systemFont(ofSize:statusSize,weight:.medium),color,right:true)
        let digits=percentValue(value)
        let pointSize:CGFloat=narrow ? (digits.count==3 ? 21:24):28
        let numeric=numberFont?.withSize(pointSize) ?? NSFont.monospacedDigitSystemFont(ofSize:pointSize,weight:.bold)
        let busy=text(digits,x-0.5,y+17+(narrow ? 24-pointSize:0),numeric,ink)
        if value != nil {
            text("%",x+busy+1,y+(narrow ? 25.5:27.5),.systemFont(ofSize:narrow ? 13:15,weight:.bold),tint)
        }
        let chart=narrow ? NSRect(x:x+55,y:y+21,width:width-55,height:20)
                         : NSRect(x:x,y:y+52,width:width,height:18)
        if cpu {
            graph(chart.insetBy(dx:1.5,dy:0))
        } else {
            memoryBar(chart.insetBy(dx:0,dy:2),value)
        }
    }
    override func draw(_ dirtyRect:NSRect) {
        if !signals && skin == .classic {drawClassic()} else {drawStyle()}
        if dirtyRect.maxY>bottomLine { drawFooter() }
    }
    private func drawClassic() {
        let narrow=layout == .narrow
        let w=bounds.width
        let edge=NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:16,yRadius:16)
        NSGradient(starting:paint(0xf8fbfe,0x202a32),ending:paint(0xf3f5fc,0x151723))?.draw(in:edge,angle:34)
        NSColor.white.withAlphaComponent(dark ? 0.17:0.88).setStroke()
        edge.lineWidth=1
        edge.stroke()
        let column=narrow ? w-24:w/2-22
        metric(true,x:12,y:10,width:column)
        metric(false,x:narrow ? 12:w/2+10,y:narrow ? 61:10,width:column)
        if !narrow {fill(.init(x:w/2,y:12,width:0.65,height:68),rule)}
        fill(.init(x:12,y:narrow ? 108:88,width:w-24,height:0.65),rule)
    }
    private func drawFooter() {
        let r=data.latest
        let narrow=layout == .narrow
        
        let sub=skin == .classic ? self.sub:ink.withAlphaComponent(0.79)
        let label=NSFont.systemFont(ofSize:11,weight:.medium)
        let amount=skin == .terminal ? NSFont.monospacedSystemFont(ofSize:10.5,weight:.semibold)
                                     : NSFont.monospacedDigitSystemFont(ofSize:11,weight:.semibold)
        func foot(_ key:String,_ value:String,_ x:CGFloat,_ y:CGFloat) {
            text(key,x,y,label,sub)
            let room:CGFloat = narrow ? 60:45
            let width=(value as NSString).size(withAttributes:[.font:amount]).width
            text(value,x+26,y,width > room ? amount.withSize(amount.pointSize*room/width):amount,ink)
        }
        drawPager()
        sf("ellipsis",menuArea.midX-1,menuArea.midY,11.5,sub)
        if showsAlert { drawAlert(); return }
        if narrow {
            foot("压缩",gb(r.compressed),13,113)
            foot("交换",gb(r.swap),13,130)
        } else {
            let chip=Metrics.chipBadge
            let size=NSFont.systemFont(ofSize:10,weight:.bold)
            if (chip as NSString).size(withAttributes:[.font:size]).width<=22 {
                fill(.init(x:12,y:94,width:26,height:16),ink.withAlphaComponent(0.09),4)
                text(chip,17,95.5,size,ink)
            }
            foot("压缩",gb(r.compressed),42,95)
            foot("交换",gb(r.swap),114,95)
        }
    }
    func update(){
        let r=data.latest
        optionsButton.setAccessibilityValue("界面风格 · "+skin.title)
        let hint="左右滑动或点页码翻页，上下滚动换风格。右键或点「…」打开菜单。"
        if showsAlert {alertButton.setAccessibilityValue(watchText)}
        if signals {
            let traffic="下载 "+Traffic.text(r.traffic.down)+"，上传 "+Traffic.text(r.traffic.up)
            let power="电池 "+r.power.level+"，"+r.power.label+" "+Energy.text(r.power.watts)+"，"+(r.power.estimate ?? r.power.state)
            cpuButton.setAccessibilityValue(traffic)
            memoryButton.setAccessibilityValue(power)
            setAccessibilityValue(traffic+"，"+power+"，"+watchText)
            toolTip=traffic+"\n"+power+"\n"+watchText+"。点对应区域查看详情。\n"+hint
        } else {
        let usage=percentValue(r.memFraction)+"%（"+gb(r.used)+" / "+String(Int(Metrics.total.rounded()))+" GB）"
        cpuButton.setAccessibilityValue(percentValue(r.cpu)+"%，"+r.thermalDetail)
        memoryButton.setAccessibilityValue(usage+"，压力"+r.pressure.text)
        var peakHint=""
        if skin == .peak {
            let c=minutePeak(data.history,cpu:true).map {percentValue($0)+"%"} ?? "—"
            let m=minutePeak(data.history,cpu:false).map {percentValue($0)+"%"} ?? "—"
            peakHint="\n最近 60 秒峰值，CPU "+c+"，内存 "+m
        }
        setAccessibilityValue("CPU "+percentValue(r.cpu)+"%，内存 "+usage+"，内存压力"+r.pressure.text+"，已压缩 "+gb(r.compressed)+"，交换 "+gb(r.swap)+"，"+r.thermalDetail+peakHint)
        toolTip="Mac · "+Metrics.chip+"   内存 "+usage+"\n"+r.thermalDetail+"\n单击 CPU 或内存看占用前 15 项，双击 CPU 打开活动监视器。\n"+hint+peakHint
        }
        let footer=(signals ? "2":"1")+(showsAlert ? watchText:gb(r.compressed)+"|"+gb(r.swap))
        if lastFooter != footer {
            needsDisplay=true
            lastFooter=footer
        } else {
            setNeedsDisplay(NSRect(x:0,y:0,width:bounds.width,height:bottomLine))
        }
    }
    func snapshot(_ url:URL) throws {
        let size=bounds.size
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(2*size.width),pixelsHigh:Int(2*size.height),
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        rep.size=size
        NSGraphicsContext.saveGraphicsState()
        let context=NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.current=NSGraphicsContext(cgContext:context.cgContext,flipped:true)
        NSColor.clear.setFill()
        bounds.fill()
        let t=NSAffineTransform();t.translateX(by:0,yBy:size.height);t.scaleX(by:1,yBy:-1);t.concat()
        draw(bounds)
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using:.png,properties:[:])!.write(to:url,options:.atomic)
    }
}
