import BurnishKit
import DownloadKit
import SwiftUI

/// Gets Restore's files: what they weigh, the download, and what went wrong. In the inspector and in Settings.
struct RestoreSetupRow: View {
    let setup: RestoreSetup
    /// Settings shows the license on its own row.
    var showsLicense = true

    var body: some View {
        switch setup.state {
        case .installed:
            EmptyView()
        case .missing:
            LabeledContent {
                Button(setup.isStarted ? "Resume" : "Download") { setup.download() }
                    .disabled(!RestoreSetup.hasEnoughMemory)
            } label: {
                Text("To download: \(setup.model.bytes.bytesText)")
                if !RestoreSetup.hasEnoughMemory {
                    Text("Restore needs a Mac with 16 GB of memory.")
                } else if showsLicense {
                    Text("License: \(RestoreModel.license)")
                }
            }
            if let problem = setup.problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
            }
        case .downloading(let progress):
            LabeledContent {
                Button("Stop") { setup.stop() }.help("What is downloaded is kept")
            } label: {
                ProgressView(value: progress?.fraction) { Text("Downloading…") } currentValueLabel: {
                    if let progress, let total = progress.total {
                        Text("\(progress.received.bytesText) of \(total.bytesText)").monospacedDigit()
                    }
                }
            }
        }
    }
}
