import UIKit
import Combine

final class Monitor: ObservableObject {
    @Published var cpu = 0.0
    @Published var ram = 0.0
    @Published var disk = 0.0
    @Published var battery = 0.0
    @Published var heat = "норм"
    private var last: (busy: Double, total: Double) = (0, 0)
    private var timer: AnyCancellable?

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        update()
        timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.update() }
    }

    func update() {
        readCPU(); readRAM(); readDisk()
        battery = max(0, Double(UIDevice.current.batteryLevel))
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: heat = "норм"
        case .fair: heat = "тепло"
        case .serious: heat = "жарко"
        default: heat = "кипит"
        }
    }

    private func readCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let t = info.cpu_ticks
        let busy = Double(t.0) + Double(t.1) + Double(t.3)
        let total = busy + Double(t.2)
        if total > last.total { cpu = max(0, min(1, (busy - last.busy) / (total - last.total))) }
        last = (busy, total)
    }

    private func readRAM() {
        var s = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &s) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let pages = Double(s.active_count) + Double(s.wire_count) + Double(s.compressor_page_count)
        ram = min(1, pages * Double(vm_kernel_page_size) / Double(ProcessInfo.processInfo.physicalMemory))
    }

    private func readDisk() {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacityForImportantUsage else { return }
        disk = 1 - Double(free) / Double(total)
    }
}
