//
//  ContentView.swift
//  DebugMemoryHogger
//
//  Created by S on 9/22/25.
//

import SwiftUI

private let bytesInMiB = 1_048_576

@MainActor
struct ContentView: View {
    @AppStorage("maxAllocatedBytes") private var storedMaxAllocatedBytes: Int = 0

    @State private var allocations: [Data] = []
    @State private var allocatedBytes: Int = 0
    @State private var hogTask: Task<Void, Never>? = nil
    @State private var hogTaskToken: UUID? = nil
    @State private var isHogging = false
    @State private var statusMessage = "Tap the button to start hogging memory."
    @State private var targetAllocationInput: String = ""

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Memory Hogger")
                    .font(.title3.weight(.semibold))
                Text(statusMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Text(formattedAllocation)
                    .font(.headline.monospacedDigit())
            }

            VStack(spacing: 12) {
                Button {
                    startHogging()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "externaldrive.fill.badge.plus")
                        Text("Fill me up")
                            .fontWeight(.semibold)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isHogging)

                HStack(alignment: .center, spacing: 12) {
                    TextField("Previous max (MB)", text: $targetAllocationInput)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.decimalPad)
                        .disabled(isHogging)

                    Button {
                        allocateTargetAmount()
                    } label: {
                        VStack {
                            Text("Allocate target")
                                .fontWeight(.semibold)
                        }
                        .frame(minWidth: 120)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isHogging || targetAllocationBytes == nil)
                }

                if let targetBytes = targetAllocationBytes {
                    Text("Target: \(byteFormatter.string(fromByteCount: Int64(targetBytes)))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if isHogging {
                ProgressView("Allocating chunks…")
                    .progressViewStyle(.circular)
            }

            Spacer()
        }
        .padding()
        .onAppear {
            syncTargetInputWithStoredMax()
        }
        .onDisappear {
            stopHogging()
        }
    }

    private var formattedAllocation: String {
        guard allocatedBytes > 0 else { return "Allocated: 0 MB" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .binary
        return "Allocated: \(formatter.string(fromByteCount: Int64(allocatedBytes)))"
    }

    private var targetAllocationBytes: Int? {
        guard let value = Double(targetAllocationInput.trimmingCharacters(in: .whitespaces)), value > 0 else {
            return nil
        }

        let bytes = Int(value * Double(bytesInMiB))
        return bytes > 0 ? bytes : nil
    }

    private var byteFormatter: ByteCountFormatter {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .binary
        return formatter
    }

    private func startHogging(targetBytes: Int? = nil) {
        guard hogTask == nil else { return }

        isHogging = true
        statusMessage = statusMessageForStart(targetBytes: targetBytes)

        let token = UUID()
        hogTaskToken = token

        let task = Task.detached(priority: .userInitiated) { [targetBytes] in
            let chunkSize = 32 * bytesInMiB // 32 MiB chunks hit limits quickly

            while !Task.isCancelled {
                let block = autoreleasepool { randomDataBlock(of: chunkSize) }
                let byteCount = block.count

                let reachedTarget = await MainActor.run { () -> Bool in
                    allocations.append(block)
                    allocatedBytes += byteCount

                    if allocatedBytes > storedMaxAllocatedBytes {
                        storedMaxAllocatedBytes = allocatedBytes
                        syncTargetInputWithStoredMax()
                    }

                    if let targetBytes {
                        statusMessage = "Allocated \(byteFormatter.string(fromByteCount: Int64(allocatedBytes))) of \(byteFormatter.string(fromByteCount: Int64(targetBytes)))."
                        return allocatedBytes >= targetBytes
                    } else {
                        statusMessage = "Chunks grabbed: \(allocations.count)"
                        return false
                    }
                }

                if reachedTarget {
                    break
                }

                // Yield briefly so the system can process UI updates between allocations.
                try? await Task.sleep(nanoseconds: 20_000_000)
            }

            await MainActor.run {
                if hogTaskToken == token {
                    isHogging = false
                    hogTask = nil
                    hogTaskToken = nil
                    if targetBytes != nil {
                        statusMessage = "Target allocation complete."
                    }
                }
            }
        }

        hogTask = task
    }

    private func statusMessageForStart(targetBytes: Int?) -> String {
        if let targetBytes {
            return "Aiming for \(byteFormatter.string(fromByteCount: Int64(targetBytes))) of RAM…"
        }
        return "Gorging on every last drop of RAM…"
    }

    private func allocateTargetAmount() {
        guard let targetBytes = targetAllocationBytes else {
            statusMessage = "Enter a positive number of megabytes."
            return
        }

        if allocatedBytes > 0 {
            stopHogging()
        }

        startHogging(targetBytes: targetBytes)
    }

    private func stopHogging() {
        hogTask?.cancel()
        hogTask = nil
        hogTaskToken = nil

        if allocatedBytes > storedMaxAllocatedBytes {
            storedMaxAllocatedBytes = allocatedBytes
            syncTargetInputWithStoredMax()
        }

        allocations.removeAll(keepingCapacity: false)
        allocatedBytes = 0
        isHogging = false
        statusMessage = "Memory hog reset."
    }

    private func syncTargetInputWithStoredMax() {
        guard storedMaxAllocatedBytes > 0 else { return }
        targetAllocationInput = megabyteString(from: storedMaxAllocatedBytes)
    }

    private func megabyteString(from bytes: Int) -> String {
        let mbValue = Double(bytes) / Double(bytesInMiB)
        if mbValue.rounded() == mbValue {
            return String(format: "%.0f", mbValue)
        }
        return String(format: "%.2f", mbValue)
    }

}

#Preview {
    ContentView()
}

private func randomDataBlock(of size: Int) -> Data {
    var data = Data(count: size)
    data.withUnsafeMutableBytes { buffer in
        guard let baseAddress = buffer.baseAddress else { return }
        arc4random_buf(baseAddress, buffer.count)
    }
    return data
}
