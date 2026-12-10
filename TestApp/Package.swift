// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "TranscriptionTestApp",
    platforms: [.iOS("17.0")],
    products: [
        .iOSApplication(
            name: "TranscriptionTest",
            targets: ["AppModule"],
            bundleIdentifier: "com.peakresponse.TranscriptionTest",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .mic),
            accentColor: .presetColor(.blue),
            supportedDeviceFamilies: [.phone, .pad],
            supportedInterfaceOrientations: [.portrait],
            capabilities: [
                .microphone(purposeString: "Records your voice so it can be transcribed."),
                .speechRecognition(purposeString: "Converts your recorded speech to text.")
            ]
        )
    ],
    dependencies: [
        .package(path: "..")
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            dependencies: [
                .product(name: "TranscriptionKit", package: "peak-ios-transcriptionkit")
            ],
            path: "Sources"
        )
    ]
)
