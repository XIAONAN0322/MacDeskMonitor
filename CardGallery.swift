import AppKit

extension Card {
    private func footerRule() {
        fill(.init(x:11,y:bottomLine,width:bounds.width-22,height:0.75),rule)
    }

    // Slanted LED segments report the current percentage, the strip below is history.
    func racing() {
        func slash(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ dx:CGFloat,_ color:NSColor) {
            let p=NSBezierPath()
            p.move(to:.init(x:x+dx,y:y))
            p.line(to:.init(x:x+w+dx,y:y))
            p.line(to:.init(x:x+w,y:y+h))
            p.line(to:.init(x:x,y:y+h))
            p.close()
            color.setFill()
            p.fill()
        }
        for x in stride(from:-110,to:Int(bounds.width),by:6) {
            slash(CGFloat(x),0,2,bottomLine,bottomLine,ink.withAlphaComponent(0.023))
        }
        for cpu in [true,false] {
            let y=(cpu ? cpuArea:memoryArea).midY
            let led=cpu ? paint(0x537900,0xd3ff36):paint(0xcf2c14,0xff644a)
            let tone=cpu ? palette.cpu:palette.memory
            let yTop=y-(narrow ? 20:14)
            for i in 0...1 {
                slash(9+CGFloat(i)*4,yTop+1,2.5,11,4,led.withAlphaComponent(i==0 ? 0.5:1))
            }
            text(label(cpu),23,yTop-1,.systemFont(ofSize:12,weight:.black),ink)
            drawHealth(cpu,narrow ? 125:10,narrow ? yTop:y+2,.systemFont(ofSize:10,weight:.semibold),
                 statusColor(cpu,normal:ink.withAlphaComponent(0.87)),right:narrow)
            let rect=narrow ? NSRect(x:10,y:y-2,width:55,height:8)
                            : NSRect(x:69,y:y-13,width:92,height:11)
            let n=narrow ? 10:16, step=rect.width/CGFloat(n)
            let amount=CGFloat(value(cpu) ?? 0)*CGFloat(n)
            for i in 0..<n {
                let x=rect.minX+CGFloat(i)*step
                let filled=max(0,min(1,amount-CGFloat(i)))
                slash(x,rect.minY,step-1.4,rect.height,4,ink.withAlphaComponent(0.14))
                if filled>0 {slash(x,rect.minY,(step-1.4)*filled,rect.height,4,led)}
            }
            graph(.init(x:rect.minX,y:rect.maxY+4,width:rect.width+3,height:narrow ? 8:11),color:tone,grid:false,dot:false,cpu:cpu)
            let right:CGFloat=narrow ? 125:233
            let size:CGFloat=narrow ? 23:29
            let name="HelveticaNeue-BoldItalic"
            let font=NSFont(name:name,size:size) ?? .boldSystemFont(ofSize:size)
            let percent=percentage(cpu)
            let width=(percent as NSString).size(withAttributes:[.font:font]).width
            let available:CGFloat=narrow ? 51:63
            let used=width>available ? font.withSize(size*available/width):font
            let height=(percent as NSString).size(withAttributes:[.font:used]).height
            text(percent,right,y+(narrow ? 8:0)-height/2,used,ink,right:true)
        }
        fill(.init(x:9,y:cpuArea.maxY,width:bounds.width-18,height:0.65),rule)
        footerRule()
    }
}

extension Card {
    private func badge(_ cpu:Bool, in box:NSRect, color:NSColor, small:Bool=false) {
        text(label(cpu),box.minX,box.minY,.systemFont(ofSize:small ? 10.5:11.5,weight:.bold),color)
        let statusSize: CGFloat = small ? (cpu && health(cpu).count > 7 ? 9:9.5):10
        drawHealth(cpu,box.maxX,box.minY+1,.systemFont(ofSize:statusSize,weight:.medium),
             statusColor(cpu,normal:ink.withAlphaComponent(0.84)),right:true)
    }

    // A single diagonal cut separates the yellow and graphite readouts.
    // Keep numbers and plots entirely within their original hit targets.
    func bladeBackground() {
        let onYellow=NSColor(rgb:0x121417)
        let yellow=paint(0xffc200,0xffd41e)
        let plate=NSBezierPath()
        let cut:[NSPoint]=narrow ? [.init(x:0,y:0),.init(x:136,y:0),.init(x:136,y:53),.init(x:0,y:57)]
                                 : [.init(x:0,y:0),.init(x:134,y:0),.init(x:110,y:88),.init(x:0,y:88)]
        plate.move(to:cut[0])
        for pt in cut.dropFirst() {plate.line(to:pt)}
        plate.close()
        yellow.setFill()
        plate.fill()
        if !narrow {
            for (offset,width):(CGFloat,CGFloat) in [(0,2),(5,1)] {
                let p=NSBezierPath()
                p.move(to:.init(x:129-offset,y:0))
                p.line(to:.init(x:105-offset,y:88))
                stroke(p,onYellow,width)
            }
        }
    }
    func blade() {
        bladeBackground()
        let onYellow=NSColor(rgb:0x121417)
        let yellow=paint(0xffc200,0xffd41e)
        for cpu in [true,false] {
            let x:CGFloat=narrow ? 11:(cpu ? 12:137)
            let y:CGFloat=narrow ? (cpu ? 8:60):9
            let w:CGFloat=narrow ? 114:(cpu ? 94:95)
            let face=cpu ? onYellow:ink
            let accent=cpu ? onYellow:paint(0xae4000,0xffd41e)
            let chip=NSRect(x:x,y:y,width:32,height:14)
            fill(chip,face,2)
            fit(label(cpu),chip,.systemFont(ofSize:10.5,weight:.black),cpu ? yellow:palette.top,center:true)
            let warning=cpu && data.latest.heat != .nominal
            let status=warning ? NSColor(rgb:0x851600):statusColor(cpu,normal:face.withAlphaComponent(0.88))
            drawHealth(cpu,x+w,y,.systemFont(ofSize:cpu && !narrow ? 9.5:10.5,weight:.semibold),status,right:true)
            let size:CGFloat=narrow ? 25:36
            let typeface=NSFont(name:"AvenirNext-HeavyItalic",size:size) ?? .systemFont(ofSize:size,weight:.black)
            fit(percentage(cpu),.init(x:x-1,y:y+(narrow ? 13:12),width:narrow ? 60:w-2,height:narrow ? 30:43),typeface,face)
            let plot=narrow ? NSRect(x:x+65,y:y+20,width:w-66,height:16)
                            : NSRect(x:x+1,y:y+55,width:cpu ? w-11:w-2,height:13)
            if cpu {
                graph(plot,color:face,grid:false,dot:false)
            } else {
                let rail=plot.insetBy(dx:0,dy:narrow ? 4:2)
                fill(rail,track)
                if let val=value(false) {
                    fill(.init(x:rail.minX,y:rail.minY,width:rail.width*val,height:rail.height),accent)
                }
                for j in 1..<10 {
                    let h=rail.height*(j==5 ? 0.74:0.42)
                    fill(.init(x:rail.minX+rail.width*CGFloat(j)/10,y:rail.minY,width:1,height:h),palette.bottom)
                }
            }
        }
        footerRule()
    }

    func analog(_ center:NSPoint, radius:CGFloat, cpu:Bool, signal:Double?=nil) {
        let tint=cpu ? palette.cpu:palette.memory
        let red=paint(0xb82318,0xff674a)
        let start:CGFloat=212, span:CGFloat=116
        func at(_ t:CGFloat,_ r:CGFloat)->NSPoint {
            let a=(start+span*t)*CGFloat.pi/180
            return NSPoint(x:center.x+cos(a)*r,y:center.y+sin(a)*r)
        }
        func band(_ a:CGFloat,_ b:CGFloat,_ color:NSColor,_ width:CGFloat) {
            let arc=NSBezierPath()
            arc.appendArc(withCenter:center,radius:radius,startAngle:start+span*a,endAngle:start+span*b,clockwise:false)
            stroke(arc,color,width)
        }
        let n=narrow ? 10:20
        band(0,0.785,tint,narrow ? 1.3:2)
        band(0.81,1,red,narrow ? 1.5:2.5)
        for k in 0...n {
            let t=CGFloat(k)/CGFloat(n)
            let tick=NSBezierPath()
            let major=k%5==0
            let inset:CGFloat=narrow ? 2:3
            let len:CGFloat=major ? (narrow ? 4:6):(narrow ? 1.7:3)
            tick.move(to:at(t,radius-inset))
            tick.line(to:at(t,radius-inset-len))
            stroke(tick,k*5>=n*4 ? red:ink.withAlphaComponent(major ? 0.90:0.58),major ? 1.15:0.65)
        }
        let origin=NSPoint(x:center.x,y:center.y-radius*0.36)
        if !narrow && !signals {
            let small=NSFont.monospacedDigitSystemFont(ofSize:8,weight:.semibold)
            text("0",center.x-radius*0.84,origin.y-4,small,sub)
            text("100",center.x+radius*0.85,origin.y-4,small,sub,right:true)
        }
        if let val=signals ? signal:value(cpu) {
            let tip=at(CGFloat(val),radius+(narrow ? 0.8:1.5))
            let a=atan2(tip.y-origin.y,tip.x-origin.x)
            let wx=sin(a)*1.65,wy = -cos(a)*1.65
            let hand=NSBezierPath()
            hand.move(to:.init(x:origin.x+wx,y:origin.y+wy))
            hand.line(to:tip)
            hand.line(to:.init(x:origin.x-wx,y:origin.y-wy))
            hand.close()
            red.setFill()
            hand.fill()
        }
        let size:CGFloat=narrow ? 3:4
        fill(.init(x:origin.x-size,y:origin.y-size,width:size*2,height:size*2),sub,size)
        fill(.init(x:origin.x-size+1,y:origin.y-size+1,width:size*2-2,height:size*2-2),palette.bottom,size-1)
        fill(.init(x:origin.x-1,y:origin.y-1,width:2,height:2),ink,1)
    }
    func needle() {
        for cpu in [true,false] {
            let tint=cpu ? palette.cpu:palette.memory
            let x:CGFloat=narrow ? 11:(cpu ? 13:135)
            let y:CGFloat=narrow ? (cpu ? 8:61):8
            let w:CGFloat=narrow ? 114:96
            badge(cpu,in:.init(x:x,y:y,width:w,height:14),color:tint)
            let pivot=narrow ? NSPoint(x:x+25,y:y+44):NSPoint(x:x+w/2,y:77)
            analog(pivot,radius:narrow ? 28:53,cpu:cpu)
            let font=NSFont.monospacedDigitSystemFont(ofSize:narrow ? 18:20,weight:.bold)
            let digits=narrow ? NSRect(x:x+55,y:y+11,width:59,height:23)
                              : NSRect(x:x-0.5,y:60,width:55,height:24)
            fit(percentage(cpu),digits,font,ink,center:narrow)
            let rect=narrow ? NSRect(x:x+59,y:y+34,width:50,height:8)
                            : NSRect(x:x+60,y:66,width:36,height:11)
            if cpu {graph(rect,color:tint,grid:false,dot:false)}
            else {level(rect.insetBy(dx:0,dy:narrow ? 2:3),color:tint,radius:1,ticks:9)}
        }
        if !narrow {fill(.init(x:122,y:12,width:0.6,height:66),rule)}
        footerRule()
    }
}

// Use the most recent sampling timestamp as the end of the visible minute.
// Missing samples do not count as zero. Nothing survives a history reset.
func minutePeak(_ history:[Reading],cpu:Bool)->Double? {
    guard let end=history.last?.date else {return nil}
    var highest:Double?
    for r in history where (0...60).contains(end.timeIntervalSince(r.date)) {
        guard let v=cpu ? r.cpu:r.memFraction else {continue}
        highest=max(highest ?? v,v)
    }
    return highest
}

extension Card {
    // Curved vanes encode load clockwise from twelve o'clock, not fan speed.
    func rotor(_ center:NSPoint,_ radius:CGFloat,_ fraction:Double?,_ tint:NSColor) {
        let base=paint(0xc9d3df,0x060b11)
        let metal=paint(0x596e82,0x91a3b6)
        func circle(_ ratio:CGFloat)->NSBezierPath {
            let r=radius*ratio
            return NSBezierPath(ovalIn:.init(x:center.x-r,y:center.y-r,width:r*2,height:r*2))
        }
        let ring=circle(1)
        base.setFill()
        ring.fill()
        stroke(ring,metal.withAlphaComponent(0.60),0.75)
        let count=16
        let step=2*CGFloat.pi/CGFloat(count)
        let load=CGFloat(fraction ?? 0)*CGFloat(count)
        for i in 0..<count {
            let angle=CGFloat(i)*step-CGFloat.pi/2
            func pt(_ distance:CGFloat,_ offset:CGFloat)->NSPoint {
                let r=radius*distance, a=angle+step*offset
                return .init(x:center.x+r*cos(a),y:center.y+r*sin(a))
            }
            let vane=NSBezierPath()
            vane.move(to:pt(0.34,-1.25))
            vane.curve(to:pt(0.89,0.02),controlPoint1:pt(0.55,-1.37),controlPoint2:pt(0.87,-0.44))
            vane.curve(to:pt(0.89,0.80),controlPoint1:pt(0.90,0.24),controlPoint2:pt(0.90,0.57))
            vane.curve(to:pt(0.34,-0.56),controlPoint1:pt(0.76,0.24),controlPoint2:pt(0.49,-0.57))
            vane.close()
            let part=min(1,max(0,load-CGFloat(i)))
            let dim=metal.withAlphaComponent(dark ? 0.32:0.40)
            dim.setFill()
            vane.fill()
            if part>0 {
                tint.withAlphaComponent(part).setFill()
                vane.fill()
            }
        }
        if let f=fraction, f>0 {
            let sweep=NSBezierPath()
            sweep.appendArc(withCenter:center,radius:radius*0.98,startAngle:-90,endAngle:-90+CGFloat(f)*360,clockwise:false)
            stroke(sweep,tint,1.6)
        }
        let hub=circle(0.28)
        NSGradient(starting:paint(0xffffff,0x4d5a68),ending:paint(0x9daec1,0x0e141c))?.draw(in:hub,angle:60)
        stroke(hub,metal.withAlphaComponent(0.75),0.6)
        base.setFill()
        circle(0.165).fill()
        (fraction == nil ? metal:tint).setFill()
        circle(0.088).fill()
    }

    func turbine() {
        for cpu in [true,false] {
            let tint=cpu ? palette.cpu:palette.memory
            let area=cpu ? cpuArea:memoryArea
            let head=narrow ? NSRect(x:53,y:area.midY-21,width:75,height:13)
                            : NSRect(x:area.midX-49,y:9,width:98,height:14)
            badge(cpu,in:head,color:tint,small:narrow)
            let center=narrow ? NSPoint(x:29,y:area.midY):NSPoint(x:area.midX-28,y:54)
            rotor(center,narrow ? 21:25,value(cpu),tint)
            let box=narrow ? NSRect(x:54,y:area.midY-11,width:73,height:26)
                           : NSRect(x:area.midX+1,y:28,width:54,height:32)
            let font=NSFont.monospacedDigitSystemFont(ofSize:narrow ? 19:22,weight:.heavy)
            fit(percentage(cpu),box,font,ink,center:true)
            let chart=narrow ? NSRect(x:57,y:area.midY+13,width:66,height:8)
                             : NSRect(x:area.midX+6,y:61,width:44,height:13)
            if cpu {graph(chart,color:tint,grid:false,dot:false)}
            else {level(chart.insetBy(dx:0,dy:narrow ? 1.5:3),color:tint,radius:1.5,ticks:10)}
        }
        if !narrow {fill(.init(x:122,y:12,width:0.6,height:67),rule)}
        footerRule()
    }

    // The colored length is current usage. The thin marker and label are the
    // largest sample in the visible minute, on exactly the same 0–100 scale.
    func peakStrip(_ rect:NSRect,now:Double?,high:Double?,cpu:Bool) {
        let count=narrow ? 16:28
        let gap:CGFloat=1.5
        let step=(rect.width+gap)/CGFloat(count)
        let active=NSBezierPath()
        let idle=NSBezierPath()
        for i in 0..<count {
            let f=CGFloat(i)/CGFloat(count-1)
            let h=rect.height*(0.45+0.55*f)
            let bar=NSRect(x:rect.minX+step*CGFloat(i),y:rect.maxY-h,width:step-gap,height:h)
            idle.appendRoundedRect(bar,xRadius:0.8,yRadius:0.8)
            let lit=min(1,max(0,CGFloat(now ?? 0)*CGFloat(count)-CGFloat(i)))
            if lit>0 {
                let w=bar.width*lit
                active.appendRoundedRect(.init(x:bar.minX,y:bar.minY,width:w,height:h),xRadius:min(0.8,w/2),yRadius:0.8)
            }
        }
        ink.withAlphaComponent(dark ? 0.17:0.15).setFill()
        idle.fill()
        if !active.isEmpty {
            let gradient=cpu ? [paint(0x007d63,0x44ebbd),paint(0x6e9000,0xc0ff59),paint(0xe06800,0xffbd48)]
                             : [paint(0x9e5700,0xffda6a),paint(0xce4900,0xff9e3a),paint(0xb92413,0xff534b)]
            NSGraphicsContext.saveGraphicsState()
            active.addClip()
            NSGradient(colors:gradient)?.draw(in:rect,angle:0)
            NSGraphicsContext.restoreGraphicsState()
        }
        if let high {
            let mark=rect.minX+rect.width*CGFloat(high)
            let pin=NSRect(x:mark-0.9,y:rect.minY,width:1.8,height:rect.height+1)
            fill(pin.insetBy(dx:-0.8,dy:-0.5),palette.bottom.withAlphaComponent(0.8),1)
            fill(pin,ink,0.8)
            fill(.init(x:mark-2.3,y:rect.minY-1,width:4.6,height:2),ink,0.8)
        }
    }

    func peak() {
        for cpu in [true,false] {
            let row=cpu ? cpuArea:memoryArea
            let high=minutePeak(data.history,cpu:cpu)
            let tint=cpu ? palette.cpu:palette.memory
            let y=row.midY
            let top=y-(narrow ? 21:18)
            text(label(cpu),11,top,.systemFont(ofSize:11.5,weight:.bold),tint)
            drawHealth(cpu,narrow ? 125:93,top+1,.systemFont(ofSize:10,weight:.medium),
                 statusColor(cpu,normal:ink.withAlphaComponent(0.85)),right:true)
            let amount=NSRect(x:10,y:y+(narrow ? -6:-7),width:narrow ? 53:74,height:26)
            fit(percentage(cpu),amount,.monospacedDigitSystemFont(ofSize:narrow ? 21:24,weight:.bold),ink)
            let marker=high.map{"峰值 "+percentValue($0)+"%"} ?? "峰值 —"
            let font=NSFont.monospacedDigitSystemFont(ofSize:narrow ? 9.5:10.5,weight:.semibold)
            text(marker,narrow ? 125:232,narrow ? y-6:top+0.5,font,tint,right:true)
            let strip=narrow ? NSRect(x:11,y:y+17,width:113,height:5)
                             : NSRect(x:102,y:y-3,width:129,height:16)
            peakStrip(strip,now:value(cpu),high:high,cpu:cpu)
            let chart=narrow ? NSRect(x:69,y:y+6,width:55,height:7)
                             : NSRect(x:102,y:top+1,width:64,height:10)
            graph(chart,color:tint,grid:false,dot:false,cpu:cpu)
        }
        fill(.init(x:11,y:cpuArea.maxY,width:bounds.width-22,height:0.6),rule)
        footerRule()
    }
}
