import CryptoKit
import Foundation
import SwiftUI

#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage

private extension Image {
    init(platformImage: PlatformImage) {
        self.init(uiImage: platformImage)
    }
}
#elseif canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage

private extension Image {
    init(platformImage: PlatformImage) {
        self.init(nsImage: platformImage)
    }
}
#endif

enum PetProfileImageChange: Sendable {
    case unchanged
    case remove
    case replace(Data)
}

actor PetProfileImageStore {
    private let fileManager = FileManager.default

    func cachedData(for path: String) throws -> Data? {
        let url = try cacheURL(for: path)
        guard fileManager.fileExists(atPath: url.path) else {
            return nil
        }
        return try Data(contentsOf: url)
    }

    func store(_ data: Data, for path: String) throws {
        let url = try cacheURL(for: path)
        try data.write(to: url, options: .atomic)
    }

    func removeCachedData(for path: String?) throws {
        guard let path else { return }
        let url = try cacheURL(for: path)
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.removeItem(at: url)
    }

    func clearAll() throws {
        let directory = try cacheDirectoryURL()
        guard fileManager.fileExists(atPath: directory.path) else { return }
        let urls = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for url in urls {
            try fileManager.removeItem(at: url)
        }
    }

    private func cacheDirectoryURL() throws -> URL {
        let directory = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("PetProfileImages", isDirectory: true)

        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        }

        return directory
    }

    private func cacheURL(for path: String) throws -> URL {
        let directory = try cacheDirectoryURL()
        let digest = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        let fileExtension = URL(fileURLWithPath: path).pathExtension
        if fileExtension.isEmpty {
            return directory.appendingPathComponent(digest)
        }
        return directory.appendingPathComponent(digest).appendingPathExtension(fileExtension)
    }
}

enum PetProfileImageProcessor {
    static func normalizedJPEGData(from originalData: Data, targetDimension: CGFloat = 320) -> Data? {
        #if canImport(UIKit)
        guard let image = UIImage(data: originalData) else {
            return nil
        }

        let targetSize = CGSize(width: targetDimension, height: targetDimension)
        let scale = max(targetSize.width / image.size.width, targetSize.height / image.size.height)
        let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let drawRect = CGRect(
            x: (targetSize.width - drawSize.width) / 2,
            y: (targetSize.height - drawSize.height) / 2,
            width: drawSize.width,
            height: drawSize.height
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            UIColor.clear.setFill()
            UIRectFill(CGRect(origin: .zero, size: targetSize))
            image.draw(in: drawRect)
        }
        return rendered.jpegData(compressionQuality: 0.82)
        #else
        return originalData
        #endif
    }

    #if canImport(UIKit)
    fileprivate static func cropLayout(for imageSize: CGSize, cropDimension: CGFloat, userScale: CGFloat) -> PetProfileImageCropLayout {
        PetProfileImageCropLayout(
            imageSize: imageSize,
            cropDimension: cropDimension,
            userScale: userScale
        )
    }

    static func croppedJPEGData(
        from image: UIImage,
        cropDimension: CGFloat,
        userScale: CGFloat,
        offset: CGSize,
        targetDimension: CGFloat = 320
    ) -> Data? {
        let safeCropDimension = max(cropDimension, 1)
        let layout = cropLayout(for: image.size, cropDimension: safeCropDimension, userScale: userScale)
        let clampedOffset = layout.clampedOffset(offset)
        let renderScale = targetDimension / safeCropDimension
        let targetSize = CGSize(width: targetDimension, height: targetDimension)
        let drawSize = CGSize(
            width: layout.renderedImageSize.width * renderScale,
            height: layout.renderedImageSize.height * renderScale
        )
        let drawOrigin = CGPoint(
            x: ((targetDimension - drawSize.width) / 2) + (clampedOffset.width * renderScale),
            y: ((targetDimension - drawSize.height) / 2) + (clampedOffset.height * renderScale)
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            UIColor.clear.setFill()
            UIRectFill(CGRect(origin: .zero, size: targetSize))
            image.draw(in: CGRect(origin: drawOrigin, size: drawSize))
        }
        return rendered.jpegData(compressionQuality: 0.82)
    }
    #endif
}

struct PetAvatarView: View {
    @EnvironmentObject private var appState: AppState

    let pet: PetProfile?
    var size: CGFloat = 28
    var overrideData: Data? = nil

    @State private var loadedData: Data?

    var body: some View {
        Group {
            if let displayData = overrideData ?? loadedData,
               let image = PlatformImage(data: displayData) {
                Image(platformImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle()
                    .fill(Color.appNeutralPanelBackground)
                    .overlay {
                        Image(systemName: "pawprint.fill")
                            .font(.system(size: size * 0.45, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle()
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
        .task(id: taskIdentifier) {
            guard overrideData == nil, let pet else {
                loadedData = nil
                return
            }
            loadedData = await appState.petAvatarData(for: pet)
        }
    }

    private var taskIdentifier: String {
        if let pet {
            return "\(pet.id.uuidString)-\(pet.profileImagePath ?? "none")"
        }
        return "none"
    }
}

struct CenteredPetSelectorLabel: View {
    let pet: PetProfile?

    var body: some View {
        HStack(spacing: 10) {
            PetAvatarView(pet: pet, size: 34)

            Text(pet?.name ?? "Select Pet")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(
            Capsule(style: .continuous)
                .fill(Color.appCardBackground)
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(Color.orange.opacity(0.2), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.03), radius: 10, x: 0, y: 4)
    }
}

#if canImport(UIKit)
private struct PetProfileImageCropLayout {
    let cropDimension: CGFloat
    let renderedImageSize: CGSize
    let maxOffset: CGSize

    init(imageSize: CGSize, cropDimension: CGFloat, userScale: CGFloat) {
        let normalizedImageSize = CGSize(
            width: max(imageSize.width, 1),
            height: max(imageSize.height, 1)
        )
        let normalizedCropDimension = max(cropDimension, 1)
        let normalizedScale = min(max(userScale, 1), 5)
        let baseScale = max(
            normalizedCropDimension / normalizedImageSize.width,
            normalizedCropDimension / normalizedImageSize.height
        )
        let totalScale = baseScale * normalizedScale

        self.cropDimension = normalizedCropDimension
        renderedImageSize = CGSize(
            width: normalizedImageSize.width * totalScale,
            height: normalizedImageSize.height * totalScale
        )
        maxOffset = CGSize(
            width: max(0, (renderedImageSize.width - normalizedCropDimension) / 2),
            height: max(0, (renderedImageSize.height - normalizedCropDimension) / 2)
        )
    }

    func clampedOffset(_ offset: CGSize) -> CGSize {
        CGSize(
            width: min(max(offset.width, -maxOffset.width), maxOffset.width),
            height: min(max(offset.height, -maxOffset.height), maxOffset.height)
        )
    }
}

private struct CircularCropMaskShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRoundedRect(in: rect, cornerSize: CGSize(width: 32, height: 32))
        path.addEllipse(in: rect.insetBy(dx: 8, dy: 8))
        return path
    }
}

struct PetProfileImageCropperSheet: View {
    let imageData: Data
    let onCancel: () -> Void
    let onSave: (Data) -> Void

    @State private var steadyScale: CGFloat = 1
    @State private var pinchScale: CGFloat = 1
    @State private var steadyOffset: CGSize = .zero
    @State private var dragOffset: CGSize = .zero

    private let zoomRange: ClosedRange<CGFloat> = 1...5

    var body: some View {
        NavigationStack {
            Group {
                if let image = UIImage(data: imageData) {
                    GeometryReader { proxy in
                        let cropDimension = min(proxy.size.width - 32, 340)
                        let activeScale = clampedScale(steadyScale * pinchScale)
                        let layout = PetProfileImageProcessor.cropLayout(
                            for: image.size,
                            cropDimension: cropDimension,
                            userScale: activeScale
                        )
                        let activeOffset = layout.clampedOffset(
                            CGSize(
                                width: steadyOffset.width + dragOffset.width,
                                height: steadyOffset.height + dragOffset.height
                            )
                        )

                        VStack(spacing: 24) {
                            Spacer(minLength: 12)

                            cropPreview(
                                image: image,
                                cropDimension: cropDimension,
                                layout: layout,
                                activeOffset: activeOffset
                            )
                            .frame(maxWidth: .infinity)

                            VStack(spacing: 8) {
                                Text("Move and zoom the photo to choose the profile picture.")
                                    .font(.subheadline.weight(.semibold))
                                    .multilineTextAlignment(.center)
                                Text("The circular preview matches how it will appear around the app.")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.horizontal, 24)

                            Spacer(minLength: 12)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .systemGroupedBackground))
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Cancel") {
                                    onCancel()
                                }
                            }
                            ToolbarItem(placement: .principal) {
                                Text("Adjust Photo")
                                    .font(.headline)
                            }
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Use Photo") {
                                    if let croppedData = PetProfileImageProcessor.croppedJPEGData(
                                        from: image,
                                        cropDimension: cropDimension,
                                        userScale: activeScale,
                                        offset: activeOffset
                                    ) {
                                        onSave(croppedData)
                                    }
                                }
                            }
                        }
                    }
                } else {
                    ContentUnavailableView("Photo Unavailable", systemImage: "photo.badge.exclamationmark")
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Cancel") {
                                    onCancel()
                                }
                            }
                        }
                }
            }
        }
    }

    private func cropPreview(
        image: UIImage,
        cropDimension: CGFloat,
        layout: PetProfileImageCropLayout,
        activeOffset: CGSize
    ) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(Color.black.opacity(0.88))

            Image(platformImage: image)
                .resizable()
                .frame(width: layout.renderedImageSize.width, height: layout.renderedImageSize.height)
                .offset(x: activeOffset.width, y: activeOffset.height)

            CircularCropMaskShape()
                .fill(Color.black.opacity(0.42), style: FillStyle(eoFill: true))

            Circle()
                .stroke(Color.white.opacity(0.95), lineWidth: 2)
                .padding(8)

            Circle()
                .stroke(Color.white.opacity(0.16), lineWidth: 10)
                .padding(8)
                .blur(radius: 8)
        }
        .frame(width: cropDimension, height: cropDimension)
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .contentShape(Rectangle())
        .gesture(dragGesture(imageSize: image.size, cropDimension: cropDimension))
        .simultaneousGesture(magnificationGesture(imageSize: image.size, cropDimension: cropDimension))
        .shadow(color: Color.black.opacity(0.12), radius: 16, x: 0, y: 12)
    }

    private func dragGesture(imageSize: CGSize, cropDimension: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let layout = PetProfileImageProcessor.cropLayout(
                    for: imageSize,
                    cropDimension: cropDimension,
                    userScale: clampedScale(steadyScale * pinchScale)
                )
                let clampedOffset = layout.clampedOffset(
                    CGSize(
                        width: steadyOffset.width + value.translation.width,
                        height: steadyOffset.height + value.translation.height
                    )
                )
                dragOffset = CGSize(
                    width: clampedOffset.width - steadyOffset.width,
                    height: clampedOffset.height - steadyOffset.height
                )
            }
            .onEnded { value in
                let layout = PetProfileImageProcessor.cropLayout(
                    for: imageSize,
                    cropDimension: cropDimension,
                    userScale: clampedScale(steadyScale * pinchScale)
                )
                steadyOffset = layout.clampedOffset(
                    CGSize(
                        width: steadyOffset.width + value.translation.width,
                        height: steadyOffset.height + value.translation.height
                    )
                )
                dragOffset = .zero
            }
    }

    private func magnificationGesture(imageSize: CGSize, cropDimension: CGFloat) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                pinchScale = value
            }
            .onEnded { value in
                let nextScale = clampedScale(steadyScale * value)
                steadyScale = nextScale
                pinchScale = 1
                let layout = PetProfileImageProcessor.cropLayout(
                    for: imageSize,
                    cropDimension: cropDimension,
                    userScale: nextScale
                )
                steadyOffset = layout.clampedOffset(
                    CGSize(
                        width: steadyOffset.width + dragOffset.width,
                        height: steadyOffset.height + dragOffset.height
                    )
                )
                dragOffset = .zero
            }
    }

    private func clampedScale(_ scale: CGFloat) -> CGFloat {
        min(max(scale, zoomRange.lowerBound), zoomRange.upperBound)
    }
}
#endif
