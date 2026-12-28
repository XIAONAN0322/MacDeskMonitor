import AppKit

enum SignalMode:String {
    case network="实时网速",power="电池与功耗",watch="异常进程提醒"
}

extension Card {
    var watchText:String {
        if let hit=incident {return hit.name+" CPU 持续偏高"}
        if hasIgnored {return "已忽略本次提醒"}
        if !watch.monitoring {return "进程提醒已关闭"}
        if watch.readable==0 {return "进程数据不可用"}
        return watch.ready ? "未发现持续高占用":"正在观察 CPU"
    }
    func drawPager() {
        let x=pagerArea.midX-12, y=pagerArea.midY, tint=palette.cpu
        let round:CGFloat=skin == .terminal ? 0.7:2
        let a:CGFloat=signals ? 4:10
        fill(.init(x:x,y:y-2,width:a,height:4),signals ? track:tint,round)
        fill(.init(x:x+a+2,y:y-2,width:14-a,height:4),signals ? tint:track,round)
        let arrow=NSBezierPath()
        arrow.move(to:.init(x:x+20,y:y-3.5))
        arrow.line(to:.init(x:x+23.5,y:y))
        arrow.line(to:.init(x:x+20,y:y+3.5))
        stroke(arrow,sub,1.4)
    }
    private func stamp(_ rows:[Int],bits:Int,x:CGFloat,y:CGFloat,unit:CGFloat,color:NSColor) {
        let path=NSBezierPath()
        for (r,row) in rows.enumerated() {
            for i in 0..<bits where (row & (1 << (bits-i-1))) != 0 {
                path.appendRect(.init(x:x+CGFloat(i)*unit,y:y+CGFloat(r)*unit,width:unit,height:unit))
            }
        }
        color.setFill();path.fill()
    }
    func drawAlert() {
        let y:CGFloat=narrow ? 123:102
        let color=incident != nil ? paint(0xae1e2b,0xff9998):(watch.ready && !hasIgnored ? palette.cpu:sub)
        if skin == .terminal {
            stamp([16,56,68,68,68,130,255,0,24],bits:8,x:12,y:y-5,unit:1.5,color:color)
        } else {sf("bell.fill",17,y+1,10.5,color)}
        if let hit=incident {
            let width:CGFloat=narrow ? 69:74
            let name=(hit.name as NSString)
            var display=hit.name
            if name.size(withAttributes:[.font:NSFont.boldSystemFont(ofSize:10.5)]).width>width {
                display=String(hit.name.prefix(9))+"…"
            }
            let f=NSFont.monospacedSystemFont(ofSize:11,weight:.bold)
            let used=min(width,(display as NSString).size(withAttributes:[.font:f]).width)
            fit(display,.init(x:30,y:y-7,width:used,height:15),f,ink)
            fit("CPU 持续偏高",narrow ? .init(x:12,y:132,width:84,height:15)
                : .init(x:36+used,y:95,width:139-used,height:15),.systemFont(ofSize:10.5,weight:.semibold),color)
        } else {
            fit(watchText,.init(x:29,y:y-6,width:narrow ? 69:137,height:15),
                .systemFont(ofSize:narrow ? 10:11,weight:.medium),ink.withAlphaComponent(0.9))
            if narrow {text("查看提醒  ›",13,132,.systemFont(ofSize:10,weight:.medium),sub)}
        }
        if !narrow {text("›",175,93,.systemFont(ofSize:14,weight:.semibold),color)}
    }

    private func signalPlot(_ rect:NSRect,_ values:[Double?],_ limit:Double,_ color:NSColor,_ network:Bool) {
        let n=narrow ? 10:20
        let latest=values.last.flatMap{$0}.map{$0/limit}
        if skin == .peak {
            peakStrip(rect,now:latest,high:values.compactMap{$0}.max().map{$0/limit},cpu:network)
            return
        }
        if skin == .terminal || skin == .racing {
            let filled=NSBezierPath(),empty=NSBezierPath()
            let cols=skin == .racing ? n-2:n
            let rows=skin == .racing ? 1:(narrow ? 3:4)
            let dx=(rect.width+1)/CGFloat(cols),dy=(rect.height+1)/CGFloat(rows)
            for i in 0..<cols {
                let index=values.count-cols+i
                let fraction=index>=0 ? (values[index] ?? 0)/limit:0
                for j in 0..<rows {
                    let x=rect.minX+CGFloat(i)*dx
                    if skin == .racing {
                        let p=CGFloat(i)<(latest ?? 0)*CGFloat(cols) ? filled:empty
                        p.move(to:.init(x:x+3,y:rect.minY));p.line(to:.init(x:x+dx+1,y:rect.minY))
                        p.line(to:.init(x:x+dx-2,y:rect.maxY));p.line(to:.init(x:x,y:rect.maxY));p.close()
                    } else {
                        let p=Double(j)<fraction*Double(rows) ? filled:empty
                        p.appendRect(.init(x:x,y:rect.maxY-CGFloat(j+1)*dy+1,width:dx-1,height:dy-1))
                    }
                }
            }
            color.setFill();filled.fill()
            color.withAlphaComponent(0.14).setFill();empty.fill()
            return
        }
        let line=NSBezierPath()
        var connected=false
        fill(.init(x:rect.minX,y:rect.maxY,width:rect.width,height:0.6),color.withAlphaComponent(0.24))
        for (i,v) in values.suffix(n).reversed().enumerated() {
            guard let v else {connected=false;continue}
            let pos=NSPoint(x:rect.maxX-rect.width*CGFloat(i)/CGFloat(n-1),y:rect.maxY-rect.height*v/limit)
            if connected {line.line(to:pos)} else {line.move(to:pos)}
            connected=true
            if i==0 {fill(.init(x:pos.x-1.5,y:pos.y-1.5,width:3,height:3),color,1.5)}
        }
        line.lineJoinStyle = .round
        stroke(line,color,skin == .paper ? 1.2:1.6)
    }
    private func signalFace(_ isNet:Bool) {
        let r=data.latest
        let title=isNet ? "下载":r.power.label
        let tag=isNet ? r.traffic.link:r.power.level
        let num=isNet ? Traffic.speed(r.traffic.down):(Energy.number(r.power.watts),r.power.watts==nil ? "":"W")
        let detail=isNet ? "↑ "+Traffic.text(r.traffic.up):(r.power.estimate ?? r.power.state)
        let values=data.history.map{isNet ? $0.traffic.down:($0.power.label==r.power.label ? $0.power.watts:nil)}
        let high=values.compactMap{$0}.max() ?? 0
        let limit=max(high,isNet ? 1024:10)
        let fraction=values.last.flatMap{$0}.map{$0/limit}
        let blade=skin == .blade
        let color=blade && isNet ? NSColor(rgb:0x15171c):isNet ? palette.cpu:(blade ? paint(0x894600,0xffd41e):palette.memory)
        let face=blade && isNet ? color:ink
        let faint=face.withAlphaComponent(0.8)
        let metricFont=NSFont.monospacedDigitSystemFont(ofSize:10.5,weight:.semibold)
        let mono=skin == .terminal
        let titleFont=NSFont.systemFont(ofSize:11,weight:.bold)
        let area=isNet ? cpuArea:memoryArea
        let x:CGFloat=narrow ? 11:(isNet ? 12:(blade ? 137:134))
        let y:CGFloat=narrow ? (isNet ? 7:59):9
        let w:CGFloat=narrow ? 114:(blade ? 93:98)
        func number(_ rect:NSRect,center:Bool=false) {
            let size:CGFloat=min(27,rect.height*0.86)
            let base:NSFont
            switch skin {
            case .racing,.blade:base=NSFont(name:"HelveticaNeue-BoldItalic",size:size) ?? .boldSystemFont(ofSize:size)
            case .paper:base=NSFont(name:"Georgia",size:size) ?? .systemFont(ofSize:size)
            case .terminal:base = .monospacedSystemFont(ofSize:size,weight:.bold)
            case .sunset:
                let font=NSFont.boldSystemFont(ofSize:size)
                base=NSFont(descriptor:font.fontDescriptor.withDesign(.rounded) ?? font.fontDescriptor,size:size) ?? font
            default:base = .monospacedDigitSystemFont(ofSize:size,weight:.bold)
            }
            let unit:NSFont=mono ? .monospacedSystemFont(ofSize:10,weight:.semibold):.systemFont(ofSize:10,weight:.bold)
            let uw=(num.1 as NSString).size(withAttributes:[.font:unit]).width
            let width=max(1,rect.width-uw-2)
            let nw=(num.0 as NSString).size(withAttributes:[.font:base]).width
            let font=nw>width ? base.withSize(size*width/nw):base
            let ns=(num.0 as NSString).size(withAttributes:[.font:font])
            let start=center ? rect.midX-(ns.width+uw+2)/2:rect.minX
            let top=rect.midY-ns.height/2
            text(num.0,start,top,font,mono || skin == .classic ? color:face)
            text(num.1,start+ns.width+2,top+font.ascender-unit.ascender,unit,color)
        }
        func header(_ xx:CGFloat,_ yy:CGFloat,_ width:CGFloat) {
            let left:CGFloat=mono ? 16:0
            if mono {
                if isNet {stamp([4,4,4,21,14,4],bits:5,x:xx+1,y:yy+2,unit:1.8,color:color)}
                else {
                    let battery=NSBezierPath(rect:.init(x:xx,y:yy+3,width:12,height:8))
                    stroke(battery,color,1.3)
                    fill(.init(x:xx+13,y:yy+5,width:1.5,height:4),color)
                    fill(.init(x:xx+1.5,y:yy+4.5,width:9*CGFloat(r.power.percent ?? 0)/100,height:5),color)
                }
            }
            if blade {
                let chip=NSRect(x:xx,y:yy,width:31,height:14)
                fill(chip,face,2)
                fit(title,chip,titleFont,isNet ? NSColor(rgb:0xffd41e):palette.top,center:true)
            } else {text(title,xx+left,yy,titleFont,mono ? face:color)}
            text(tag,xx+width,yy+0.5,metricFont,isNet ? faint:color,right:true)
        }
        if !narrow && skin.usesRows {
            let mid=area.midY
            let left:CGFloat=skin == .racing ? 19:12
            if skin == .racing {
                for i in 0...1 {
                    let p=NSBezierPath();let a=CGFloat(i*4)
                    p.move(to:.init(x:8+a,y:mid-3));p.line(to:.init(x:12+a,y:mid-14));stroke(p,color,2)
                }
            }
            text(title,left,mid-17,titleFont,color)
            text(tag,11,mid+1,metricFont,faint)
            number(.init(x:56,y:mid-14,width:84,height:28))
            fit(detail,.init(x:146,y:mid-17,width:86,height:14),metricFont,face)
            signalPlot(.init(x:147,y:mid+2,width:81,height:11),values,limit,color,isNet)
        } else if skin == .turbine || skin == .dials || skin == .needle {
            let center=NSPoint(x:narrow ? 29:x+w/2,y:narrow ? area.midY:32)
            if skin == .turbine {
                rotor(center,narrow ? 20:15,fraction,color)
            } else if skin == .needle {
                analog(.init(x:center.x,y:narrow ? center.y+17:57),radius:narrow ? 22:33,cpu:isNet,signal:fraction)
            } else {
                let radius:CGFloat=narrow ? 18:14
                func ring(_ end:CGFloat,_ tint:NSColor) {
                    let p=NSBezierPath()
                    p.appendArc(withCenter:center,radius:radius,startAngle:125,endAngle:125+290*end)
                    stroke(p,tint,3.5)
                }
                ring(1,track)
                if let fraction,fraction>0 {ring(fraction,color)}
                sf(isNet ? "arrow.down":"bolt.fill",center.x,center.y,11,color)
            }
            if narrow {
                header(54,y,73)
                number(.init(x:54,y:y+12,width:75,height:21))
                fit(detail,.init(x:54,y:y+32,width:75,height:12),metricFont,faint)
            } else {
                header(x,5,w)
                number(.init(x:x,y:46,width:w,height:23),center:true)
                fit(detail,.init(x:x,y:69,width:w,height:13),metricFont,faint,center:true)
            }
        } else {
            header(x,y,w)
            if narrow {
                number(.init(x:x,y:y+13,width:76,height:20))
                fit(detail,.init(x:x,y:y+32,width:w,height:13),metricFont,faint)
                signalPlot(.init(x:x+79,y:y+17,width:33,height:12),values,limit,color,isNet)
            } else {
                number(.init(x:x-1,y:y+13,width:w,height:28))
                if isNet {
                    text("↑ 上传",x,y+41,.systemFont(ofSize:10,weight:.medium),faint)
                    text(Traffic.text(r.traffic.up),x+w,y+41,metricFont,face,right:true)
                } else {
                    fit(detail,.init(x:x,y:y+40,width:w,height:15),metricFont,face)
                }
                signalPlot(.init(x:x,y:y+58,width:blade && isNet ? w-8:w,height:skin == .sunset ? 9:12),
                           values,limit,color,isNet)
            }
        }
    }
    func drawSignals() {
        switch skin {
        case .terminal:terminalGrid()
        case .sunset:sunsetSky()
        case .blade:bladeBackground()
        case .racing:
            let slashes=NSBezierPath()
            for x in stride(from:-100,to:Int(bounds.width),by:7) {
                slashes.move(to:.init(x:CGFloat(x),y:bottomLine))
                slashes.line(to:.init(x:CGFloat(x)+bottomLine,y:0))
            }
            stroke(slashes,ink.withAlphaComponent(0.024),2)
        default:break
        }
        if skin != .blade && skin != .sunset {
            if narrow || skin.usesRows {fill(.init(x:11,y:cpuArea.maxY,width:bounds.width-22,height:0.65),rule)}
            else {fill(.init(x:122,y:11,width:0.75,height:68),rule)}
        }
        signalFace(true);signalFace(false)
        fill(.init(x:11,y:bottomLine,width:bounds.width-22,height:0.75),skin == .terminal ? palette.cpu.withAlphaComponent(0.25):rule)
    }
}
