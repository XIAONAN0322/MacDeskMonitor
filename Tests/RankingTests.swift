import Foundation
import Darwin

// Synthetic values only. No running applications or quit requests.
@main struct RankingTests {
    static func main() {
        let boundaries:[(Double,TemperatureBand)] = [(32,.green),(59.49,.green),(59.5,.yellow),
            (74.49,.yellow),(74.5,.orange),(85,.orange),(94.49,.orange),(94.5,.red),(105,.red)]
        for (degrees,expected) in boundaries {
            let reading=CPUTemperature([degrees])!
            precondition(reading.averageBand == expected && reading.hottestBand == expected)
        }
        let mixed=CPUTemperature([54,96])!
        precondition(mixed.averageBand == .orange && mixed.hottestBand == .red)
        for state in [ProcessInfo.ThermalState.nominal,.fair,.serious,.critical] {
            let r=Reading(heat:state,temperature:mixed)
            precondition(r.heatLabel == "75°C "+r.heatText && r.temperature?.averageBand == .orange)
        }
        let keys = CPUThermometer.keys(for:"M5")
        precondition(keys.count == 10 && Set(keys).count == 10 && keys.allSatisfy { $0.utf8.count == 4 })
        precondition(CPUThermometer.keys(for:"M5 Max").isEmpty && CPUThermometer.keys(for:"Mac").isEmpty)
        for bad in [Double.nan,.infinity,-1,0,131] {
            precondition(CPUTemperature([77,bad]) == nil)
        }
        precondition(CPUTemperature([]) == nil)
        let temp=CPUTemperature([50.5,69.5,90])!
        precondition(temp.mean == 70 && temp.averageText == "70°C" && temp.hottestText == "90°C")
        var reading=Reading(heat:.serious,temperature:temp)
        precondition(reading.heatLabel == "70°C 偏热" && reading.thermalDetail.contains("最热 90°C"))
        reading.temperature=nil
        precondition(reading.heatLabel == "热状态偏热" && !reading.thermalDetail.contains("°C"))
        print("温度均值、最热测点、缺失与异常值回退测试通过")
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
