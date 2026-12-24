// SPDX-License-Identifier: MIT
#if os(macOS)
    import Combine
    import Foundation
    @preconcurrency import ScreenCaptureKit

    /// The system picker grants access to one selected source. This object never starts a recording stream.
    @MainActor
    final class LiveWindowPicker: NSObject, ObservableObject {
        private static weak var owner: LiveWindowPicker?
        private let picker = SCContentSharingPicker.shared
        private var previousConfiguration: SCContentSharingPickerConfiguration?
        private var completion: ((Result<Data, Error>) -> Void)?
        private var capture: Task<Void, Never>?
        private var token = UUID()

        func choose(_ completion: @escaping (Result<Data, Error>) -> Void) {
            guard Self.owner == nil, !picker.isActive else {
                completion(.failure(NetworkFault.overloaded))
                return
            }
            #if compiler(>=6.4)
                if #available(macOS 27, *), !picker.isAvailable {
                    completion(.failure(VeyFault.unavailable))
                    return
                }
            #endif
            Self.owner = self
            token = UUID()
            self.completion = completion
            previousConfiguration = picker.defaultConfiguration
            var config = SCContentSharingPickerConfiguration()
            config.allowedPickerModes = [.singleWindow, .singleDisplay]
            config.allowsChangingSelectedContent = false
            picker.defaultConfiguration = config
            picker.add(self)
            picker.isActive = true
            picker.present()
        }

        func cancel() {
            finish(.failure(CancellationError()))
        }

        private func finish(_ result: Result<Data, Error>) {
            guard Self.owner === self else { return }
            token = UUID()
            capture?.cancel()
            capture = nil
            picker.remove(self)
            picker.isActive = false
            if let previousConfiguration { picker.defaultConfiguration = previousConfiguration }
            previousConfiguration = nil
            Self.owner = nil
            let deliver = completion
            completion = nil
            deliver?(result)
        }

        private func snapshot(_ filter: SCContentFilter) {
            guard Self.owner === self, capture == nil else { return }
            let ticket = token
            let content = filter.contentRect
            guard
                let dimensions = Self.dimensions(
                    width: content.width, height: content.height,
                    pixelScale: CGFloat(filter.pointPixelScale))
            else {
                finish(.failure(VeyFault.invalidFile))
                return
            }
            let config = SCStreamConfiguration()
            config.capturesAudio = false
            config.showsCursor = false
            config.width = dimensions.width
            config.height = dimensions.height
            config.scalesToFit = true
            // Capture only after the system picker reports a selection. The frame stays in memory
            // until the user confirms sharing it with the active service.
            capture = Task { [weak self] in
                do {
                    try Task.checkCancellation()
                    let image = try await SCScreenshotManager.captureImage(
                        contentFilter: filter, configuration: config)
                    try Task.checkCancellation()
                    let bytes = try await LiveImages.shared.frame(image)
                    guard ticket == self?.token else { return }
                    self?.finish(.success(bytes))
                } catch {
                    if ticket == self?.token { self?.finish(.failure(error)) }
                }
            }
        }

        nonisolated static func dimensions(width: CGFloat, height: CGFloat, pixelScale: CGFloat)
            -> (width: Int, height: Int)?
        {
            guard width.isFinite, height.isFinite, pixelScale.isFinite, width > 0, height > 0, pixelScale > 0
            else { return nil }
            let scale = min(pixelScale, CGFloat(LiveImages.maxSide) / max(width, height))
            return (max(1, Int((width * scale).rounded())), max(1, Int((height * scale).rounded())))
        }
    }

    extension LiveWindowPicker: SCContentSharingPickerObserver {
        nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?)
        {
            guard stream == nil else { return }
            Task { @MainActor [weak self] in self?.cancel() }
        }

        nonisolated func contentSharingPicker(
            _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter,
            for stream: SCStream?
        ) {
            guard stream == nil else { return }
            Task { @MainActor [weak self] in self?.snapshot(filter) }
        }

        nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
            Task { @MainActor [weak self] in self?.finish(.failure(VeyFault.unavailable)) }
        }
    }
#endif
