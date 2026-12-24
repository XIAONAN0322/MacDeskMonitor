import AppKit
import SwiftUI

private final class DetailPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    var escape:(()->Void)?
    var lostKey:(()->Void)?
    var lastPress:TimeInterval = -10
    override func resignKey() {
        super.resignKey()
        lostKey?()
    }
    override func sendEvent(_ event:NSEvent) {
        if [.leftMouseDown,.rightMouseDown,.otherMouseDown].contains(event.type) {
            lastPress=ProcessInfo.processInfo.systemUptime
        }
        if event.type == .keyDown && event.keyCode == 53 {
            escape?()
        } else {
            super.sendEvent(event)
        }
    }
}

@MainActor final class MemoryPanel:NSObject {
    private(set) var model=MemoryModel()
    private var detail:DetailPanel?
    var skin:CardSkin = .classic {
        didSet {
            if skin != oldValue, let view=detail?.contentView as? NSHostingView<MemoryView> {
                view.rootView.skin=skin
            }
        }
    }
    func setAppearance(dark:Bool) {
        detail?.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
    }
    private var localClick:Any?
    private var externalClick:Any?
    private var activation: NSObjectProtocol?
    var visible:Bool {detail?.isVisible==true}

    func present(beside anchor:NSPanel,dark:Bool,mode:Ranking = .memory) {
        guard let screen=anchor.screen ?? NSScreen.main else {return}
        if let detail,detail.isVisible,model.mode==mode {
            detail.makeKeyAndOrderFront(nil)
            return
        }
        dismiss()
        model=MemoryModel(mode:mode)
        let area=screen.visibleFrame.insetBy(dx:10,dy:10)
        let size=NSSize(width:min(398,area.width),height:min(564,area.height))
        let source=anchor.frame
        let right=source.maxX+10
        let left=source.minX-size.width-10
        var x=right+size.width<=area.maxX ? right:left
        var y=source.maxY-size.height
        if x<area.minX {
            x=source.minX
            y=source.midY>area.midY ? source.minY-size.height-10:source.maxY+10
        }
        let point=NSPoint(x:min(area.maxX-size.width,max(area.minX,x)),y:min(area.maxY-size.height,max(area.minY,y)))
        let win=DetailPanel(contentRect:NSRect(origin:point,size:size),styleMask:[.borderless,.nonactivatingPanel],
                            backing:.buffered,defer:false)
        win.title=mode == .cpu ? "CPU 占用":"内存占用"
        win.isReleasedWhenClosed=false
        win.isOpaque=false
        win.backgroundColor = .clear
        win.hasShadow=true
        win.level = .floating
        win.hidesOnDeactivate=false
        win.isFloatingPanel=true
        win.becomesKeyOnlyIfNeeded=false
        win.collectionBehavior=[.canJoinAllSpaces,.canJoinAllApplications,.fullScreenAuxiliary,.ignoresCycle]
        win.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
        win.escape={ [weak self] in
            guard let self else {return}
            if self.model.confirmation.isEmpty {self.dismiss()} else {self.model.cancelQuit()}
        }
        let content=MemoryView(model:model,skin:skin,close:{ [weak self] in self?.dismiss() })
        let hosted=NSHostingView(rootView:content)
        hosted.sizingOptions=[]
        hosted.frame=NSRect(origin:.zero,size:size)
        win.contentView=hosted
        detail=win
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
        watchClicks(on:win,beside:anchor)
        win.lostKey={ [weak self,weak win] in
            // Let a click in a SwiftUI control finish before deciding the user left.
            let time=ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.asyncAfter(deadline:.now()+0.14) { [weak self,weak win] in
                guard let self,let win,self.detail===win,!win.isKeyWindow,
                      win.lastPress < time-0.20,!self.model.busy else {return}
                self.dismiss()
            }
        }
        activation=NSWorkspace.shared.notificationCenter.addObserver(
            forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main
        ) { [weak self,weak win] note in
            guard let app=note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != getpid(),app.activationPolicy == .regular else {return}
            MainActor.assumeIsolated {
                guard let self,let win,self.detail===win,!self.model.busy,
                      ProcessInfo.processInfo.systemUptime-win.lastPress>0.20 else {return}
                self.dismiss()
            }
        }
        model.start()
    }
    // Observe mouse presses only while the list is open. Changes of focus can
    // also happen inside a non-activating panel, without a click outside it.
    private func watchClicks(on win:DetailPanel,beside anchor:NSPanel) {
        let presses:NSEvent.EventTypeMask=[.leftMouseDown,.rightMouseDown,.otherMouseDown]
        localClick=NSEvent.addLocalMonitorForEvents(matching:presses) { [weak self,weak win,weak anchor] event in
            guard let self,let win,self.detail === win,event.window !== win else {return event}
            if let anchor,event.window === anchor,event.type == .leftMouseDown,
               !event.modifierFlags.contains(.control),let card=anchor.contentView as? Card,
               card.ranking(at:card.convert(event.locationInWindow,from:nil)) != nil {
                // Each metric toggles on mouse-up. Don't dismiss and immediately reopen.
                return event
            }
            self.dismiss()
            return event
        }
        externalClick=NSEvent.addGlobalMonitorForEvents(matching:presses) { [weak self,weak win] _ in
            guard let self,let win,self.detail === win else {return}
            self.dismiss()
        }
    }
    func dismiss() {
        if let localClick {NSEvent.removeMonitor(localClick);self.localClick=nil}
        if let externalClick {NSEvent.removeMonitor(externalClick);self.externalClick=nil}
        if let activation {NSWorkspace.shared.notificationCenter.removeObserver(activation);self.activation=nil}
        detail?.lostKey=nil
        detail?.orderOut(nil)
        detail?.contentView=nil
        detail=nil
        model.stop()
    }
}
