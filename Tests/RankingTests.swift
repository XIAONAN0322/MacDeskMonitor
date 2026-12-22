import Foundation
import Darwin

// Synthetic values only. No running applications or quit requests.
@main struct RankingTests {
    static func main() {
        let h0=Counters(user:UInt32.max,system:1,idle:1,nice:1)
        let h1=Counters(user:2,system:3,idle:6,nice:1)
        let parts=h1.distribution(since:h0)!
        precondition(parts.user==0.3 && parts.system==0.2 && parts.idle==0.5 && parts.busy==0.5)
        precondition(h1.distribution(since:h1)==nil)
        func fixture(_ number:Int, _ birth:UInt64,_ ticks:UInt64,_ t:UInt64) -> ProcessMemory {
            var u=rusage_info_v2()
            u.ri_proc_start_abstime=birth
            u.ri_user_time=ticks
            let id=ProcessKey(pid:pid_t(number),seconds:100,micros:42)
            return ProcessMemory(id:id,uid:nil,name:"Test",executable:"",bytes:UInt64(100-number),sample:CPUSample(u,instant:t))
        }
        let initial=(1...40).map{fixture($0,1,50,100)}
        var later=(1...40).map{fixture($0,1,50+UInt64($0),200)}
        later[39]=fixture(40,2,95,200)
        later[38]=fixture(39,1,40,200)
        later[37]=fixture(38,1,51,100)
        later[36]=fixture(37,1,60,200)
        later[36].sample=nil
        later.append(fixture(41,1,63,200))
        let mock=CPUSample.measure(later,since:initial)
        precondition(mock.suffix(5).allSatisfy{$0.cpu==nil})
        let top=MemoryItem.topCPU([],mock,onlyApps:false)
        precondition(top.map{$0.id.pid}==Array(22...36).reversed().map{pid_t($0)})
        precondition(top.first!.cpu==36/(100*Double(Metrics.cores)))
        precondition(MemoryItem.topCPU([],mock,onlyApps:true).isEmpty)
        precondition(SystemCPU.centiseconds("267:46.04")==1606604)
        precondition(SystemCPU.centiseconds("0:99.99")==nil)
        precondition(SystemCPU.centiseconds("invalid")==nil)
        var base=mach_timebase_info_data_t()
        precondition(mach_timebase_info(&base)==KERN_SUCCESS)
        let oneSecond=UInt64(1_000_000_000)*UInt64(base.denom)/UInt64(base.numer)
        let before=CPUSample(start:"A",centiseconds:14,instant:100)
        let after=CPUSample(start:"A",centiseconds:114,instant:100+oneSecond)
        let other=CPUSample(start:"B",centiseconds:114,instant:100+oneSecond)
        precondition(abs(after.share(since:before)!-1/Double(Metrics.cores))<0.000001)
        precondition(other.share(since:before)==nil)
        precondition(after.share(since:initial.first!.sample!)==nil)
        let memory=MemoryItem.top([],mock,onlyApps:false)
        precondition(memory.map{$0.id.pid}==Array(1...15).map{pid_t($0)})
        print("CPU 与内存排序、进程身份、系统读数和计数器测试通过")
    }
}
