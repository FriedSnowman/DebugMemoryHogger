//
//  ContentView.swift
//  DebugMemoryHogger
//
//  Created by S on 9/22/25.
//

import SwiftUI

@MainActor
struct ContentView: View {
    @State private var allocations: [Data] = []
    @State private var allocatedBytes: Int = 0
    @State private var hogTask: Task<Void, Never>? = nil
    @State private var isHogging = false
    @State private var statusMessage = "Tap the button to start hogging memory."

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

            if isHogging {
                ProgressView("Allocating chunks…")
                    .progressViewStyle(.circular)
            }

            Spacer()
        }
        .padding()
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

    private func startHogging() {
        guard hogTask == nil else { return }

        isHogging = true
        statusMessage = "Gorging on every last drop of RAM…"

        hogTask = Task.detached(priority: .userInitiated) {
            let chunkSize = 32 * 1_048_576 // 32 MiB chunks hit limits quickly

            while !Task.isCancelled {
                autoreleasepool {
                    let block = Data(repeating: 0xA5, count: chunkSize)
                    let byteCount = block.count

                    await MainActor.run {
                        allocations.append(block)
                        allocatedBytes += byteCount
                        statusMessage = "Chunks grabbed: \(allocations.count)"
                    }
                }

                // Yield briefly so the system can process UI updates between allocations.
                try? await Task.sleep(nanoseconds: 20_000_000)
            }

            await MainActor.run {
                isHogging = false
                hogTask = nil
            }
        }
    }

    private func stopHogging() {
        hogTask?.cancel()
        hogTask = nil
        allocations.removeAll(keepingCapacity: false)
        allocatedBytes = 0
        isHogging = false
        statusMessage = "Memory hog reset."
    }
}

#Preview {
    ContentView()
}
