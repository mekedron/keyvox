import KeyVoxModels
import Foundation
import KeyVoxCore

enum DictationModelID: String, CaseIterable, Identifiable, Codable, Sendable {
    case whisperBase = "whisper-base"
    case parakeetTdtV3 = "parakeet-tdt-v3"
    case parakeetUltra = "parakeet-ultra"
    case gigaAMV4 = "gigaam-v4"

    nonisolated var id: String { rawValue }

    nonisolated var installDirectoryName: String {
        switch self {
        case .whisperBase:
            return "whisper"
        case .parakeetTdtV3:
            return "parakeet"
        case .parakeetUltra:
            return "parakeet-ultra"
        case .gigaAMV4:
            return "gigaam"
        }
    }

    nonisolated var providerDisplayName: String {
        switch self {
        case .whisperBase:
            return "Whisper"
        case .parakeetTdtV3:
            return "Parakeet"
        case .parakeetUltra:
            return "Parakeet Ultra"
        case .gigaAMV4:
            return "GigaAM"
        }
    }

    nonisolated var provider: AppSettingsStore.ActiveDictationProvider {
        switch self {
        case .whisperBase:
            return .whisper
        case .parakeetTdtV3:
            return .parakeet
        case .parakeetUltra:
            return .parakeetUltra
        case .gigaAMV4:
            return .gigaAM
        }
    }
}

enum DictationModelInstallLayout: Equatable, Sendable {
    case subdirectory(String)
}

struct DictationModelArtifact: Equatable, Sendable {
    let relativePath: String
    let remoteURL: URL
    let expectedSHA256: String
    let progressTotalBytes: Int64
    let retainedAfterInstall: Bool
}

struct DictationModelDescriptor: Equatable, Sendable {
    let id: DictationModelID
    let displayName: String
    let installLayout: DictationModelInstallLayout
    let artifacts: [DictationModelArtifact]
    let requiredDownloadBytes: Int64
}

enum DictationModelCatalog {
    nonisolated static let manifestFilename = "install-manifest.json"
    nonisolated private static let parakeetRevision = "aed02740059203c4a87495924f685de3722ae9ce"
    nonisolated private static let parakeetRepository = "FluidInference/parakeet-tdt-0.6b-v3-coreml"
    /// moondream's post-training of Parakeet TDT v3, converted to Core ML with v3's file contract.
    nonisolated private static let parakeetUltraRevision = "95eaa59a39d4394f047a4dc5cce480388a60d1b6"
    nonisolated private static let parakeetUltraRepository = "FluidInference/parakeet-ultra-coreml"
    /// Sber's GigaAM-v4 e2e RNN-T head (punctuated, capitalized Russian and English), exported to
    /// Core ML as `.mlpackage` bundles that the install compiles on the device.
    nonisolated private static let gigaAMRevision = "4501b92b55f6a6d22adc2bbd3f58491b999e0d32"
    nonisolated private static let gigaAMRepository = "smkrv/gigaam-v4-e2e-rnnt-coreml"
    /// The compiled bundles a GigaAM install keeps in place of the downloaded packages.
    nonisolated static let gigaAMCompiledModelDirectoryNames = GigaAMDictationModel.compiledModelDirectoryNames

    nonisolated private static let whisperCoreMLZipURL = URL(
        string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/\(WhisperBaseModelArtifact.revision)/ggml-base-encoder.mlmodelc.zip"
    )!

    nonisolated static func descriptor(for modelID: DictationModelID) -> DictationModelDescriptor {
        switch modelID {
        case .whisperBase:
            return DictationModelDescriptor(
                id: .whisperBase,
                displayName: "Whisper Base",
                installLayout: .subdirectory("whisper"),
                artifacts: [
                    DictationModelArtifact(
                        relativePath: WhisperBaseModelArtifact.filename,
                        remoteURL: WhisperBaseModelArtifact.downloadURL,
                        expectedSHA256: ModelArtifacts.ggmlBaseSHA256,
                        progressTotalBytes: 140_000_000,
                        retainedAfterInstall: true
                    ),
                    DictationModelArtifact(
                        relativePath: "ggml-base-encoder.mlmodelc.zip",
                        remoteURL: whisperCoreMLZipURL,
                        expectedSHA256: ModelArtifacts.coreMLZipSHA256,
                        progressTotalBytes: 50_000_000,
                        retainedAfterInstall: false
                    )
                ],
                requiredDownloadBytes: 220_000_000
            )
        case .parakeetTdtV3:
            return DictationModelDescriptor(
                id: .parakeetTdtV3,
                displayName: "Parakeet TDT v3",
                installLayout: .subdirectory("parakeet"),
                artifacts: parakeetArtifacts,
                requiredDownloadBytes: 360_000_000
            )
        case .parakeetUltra:
            return DictationModelDescriptor(
                id: .parakeetUltra,
                displayName: "Parakeet Ultra",
                installLayout: .subdirectory("parakeet-ultra"),
                artifacts: parakeetUltraArtifacts,
                requiredDownloadBytes: 680_000_000
            )
        case .gigaAMV4:
            return DictationModelDescriptor(
                id: .gigaAMV4,
                displayName: "GigaAM v4",
                installLayout: .subdirectory("gigaam"),
                artifacts: gigaAMArtifacts,
                // The download, plus room for the compiled copy made before the packages go.
                requiredDownloadBytes: 1_000_000_000
            )
        }
    }

    /// The model packages are compiled at install and then deleted, so only their hashes stay,
    /// in the manifest; the compiled bundles are checked in their place.
    nonisolated private static var gigaAMArtifacts: [DictationModelArtifact] {
        [
            gigaAMArtifact("tokens.json", "378b4f20614bff4a70560d1b2b434a78a4d2e38dca24b4a80d8765149acf061d", 1, retained: true),
            gigaAMArtifact("GigaAMv4Encoder.mlpackage/Manifest.json", "0630272118ee26be7fcdc12f25ee31ad03b9ed736fccef2ace635fb176894a00", 1),
            gigaAMArtifact("GigaAMv4Encoder.mlpackage/Data/com.apple.CoreML/model.mlmodel", "8a7ccad1d408d7bd0abf1cb33ea4230cb42e5907792f63e1a82f87f5f2dcc695", 1_192_895),
            gigaAMArtifact("GigaAMv4Encoder.mlpackage/Data/com.apple.CoreML/weights/weight.bin", "4b603bf7fd65eb51f271b4104afcf6345ec6f3c46fc559cb4551a9cd4e9fd6f8", 474_624_576),
            gigaAMArtifact("GigaAMv4DecoderStep.mlpackage/Manifest.json", "17318ef018cd07c2f0e3846df372cb71ffb26428e3900a011372ab292b843395", 1),
            gigaAMArtifact("GigaAMv4DecoderStep.mlpackage/Data/com.apple.CoreML/model.mlmodel", "6c38066ce00c07e8f7b09204b62dfd0a7a377d59d1c98b8a8bba3791951c9e4b", 1),
            gigaAMArtifact("GigaAMv4DecoderStep.mlpackage/Data/com.apple.CoreML/weights/weight.bin", "b31da45fb56c79e1b9cb2d39ff63ef907e8eb8d554f21f5506e9bf8ed8f24b46", 4_594_240),
            gigaAMArtifact("GigaAMv4JointStep.mlpackage/Manifest.json", "1ae2246d802402d8edff4c3e9c0afe697f3b8e24c54d1c90287ecd7bd84c1cf0", 1),
            gigaAMArtifact("GigaAMv4JointStep.mlpackage/Data/com.apple.CoreML/model.mlmodel", "37ba1347756fa1c3f248b8eb8490ac05f7b07b1c3852aa4d5ba6d859867054a2", 1),
            gigaAMArtifact("GigaAMv4JointStep.mlpackage/Data/com.apple.CoreML/weights/weight.bin", "504e10d0822ad73a34702686a08dca7851a3cced785a986521377a12042846dd", 2_711_808),
        ]
    }

    nonisolated private static func gigaAMArtifact(
        _ relativePath: String,
        _ sha256: String,
        _ progressTotalBytes: Int64,
        retained: Bool = false
    ) -> DictationModelArtifact {
        let downloaded = artifact(
            relativePath,
            sha256,
            progressTotalBytes,
            repository: gigaAMRepository,
            revision: gigaAMRevision
        )
        return DictationModelArtifact(
            relativePath: downloaded.relativePath,
            remoteURL: downloaded.remoteURL,
            expectedSHA256: downloaded.expectedSHA256,
            progressTotalBytes: downloaded.progressTotalBytes,
            retainedAfterInstall: retained
        )
    }

    nonisolated private static var parakeetUltraArtifacts: [DictationModelArtifact] {
        [
            ultraArtifact("config.json", "965c69bf500c7be18958df6438dc1ba897721690ae412937ca7c91e28cec1870", 1),
            ultraArtifact("parakeet_vocab.json", "7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735", 1),
            ultraArtifact("Preprocessor.mlmodelc/analytics/coremldata.bin", "c9beeb989c8d66f8be11df59bc6df277ec76cee404f6865b46243835ef562f6d", 1),
            ultraArtifact("Preprocessor.mlmodelc/coremldata.bin", "dbde3f2300842c1fd51ef3ff948a0bcffe65ffd2dca10707f2509f32c1d65b1d", 1),
            ultraArtifact("Preprocessor.mlmodelc/metadata.json", "2a98699e22d279dd37fa1d238aeb1c6db1df0d6fad687775324157689d8f3acf", 1),
            ultraArtifact("Preprocessor.mlmodelc/model.mil", "4b8518a956450fec57f06c2a21bdffc26973f7f1fa6842fb38fe917f896b6b93", 1),
            ultraArtifact("Preprocessor.mlmodelc/weights/weight.bin", "129b76e3aeafa8afa3ea76d995b964b145fe83700d579f6ff42c4c38fa0968ea", 491_072),
            ultraArtifact("Encoder.mlmodelc/analytics/coremldata.bin", "d87101d824d6723cf95304da33755c3c60e762663b9ef2b0c4bd0aa166a09a0d", 1),
            ultraArtifact("Encoder.mlmodelc/coremldata.bin", "397a84a4062f563cbc5f56077c674f09a61d85be5090f61d2f1932afb92ac0fe", 1),
            ultraArtifact("Encoder.mlmodelc/model.mil", "f5d601568a4171d99a314c0fe3f6bc67715da2623732a3fb566e050ea83e5848", 1),
            ultraArtifact("Encoder.mlmodelc/weights/weight.bin", "315ba01f33cadbf601d43ac7f5c86208b7aa75fdaa34705c9869d5abe3521c9b", 594_211_328),
            ultraArtifact("Decoder.mlmodelc/analytics/coremldata.bin", "fe92b6cfaa012abd5248c0bc877832f19807015abffc60d87b8ccc8ccb48b3b5", 1),
            ultraArtifact("Decoder.mlmodelc/coremldata.bin", "3b06e66768f0df7e21795f50e2b29300e33eeb1a2579dc42c695279c2d308497", 1),
            ultraArtifact("Decoder.mlmodelc/model.mil", "956f600207f88396017ca5c96cfa3acd5bfee60835a5b44b762e033a8fb28955", 1),
            ultraArtifact("Decoder.mlmodelc/weights/weight.bin", "02a0d219f281b9665bc10c8768649403b2eebbbf4b44c627041d948e0de11bb4", 23_604_992),
            ultraArtifact("JointDecisionv3.mlmodelc/analytics/coremldata.bin", "68d38ca646aebafa7a9329e2efda50f5767c49e89fdb5f77f212072bb66f97c4", 1),
            ultraArtifact("JointDecisionv3.mlmodelc/coremldata.bin", "5e3af5a4ce686f6c237cadbd9284e10d333bc0e1546633cd0e430e6194044bc4", 1),
            ultraArtifact("JointDecisionv3.mlmodelc/model.mil", "791b3c3cf3eb2079c84623fc880f6bba008d1366e5f8b03e9a8ed8bd4d7194a0", 1),
            ultraArtifact("JointDecisionv3.mlmodelc/weights/weight.bin", "3f310b85b82341c53ec383025ab094a4e462ee1c592e1ad7c6bfe39cff66ca25", 12_642_764),
        ]
    }

    nonisolated private static func ultraArtifact(
        _ relativePath: String,
        _ sha256: String,
        _ progressTotalBytes: Int64
    ) -> DictationModelArtifact {
        artifact(
            relativePath,
            sha256,
            progressTotalBytes,
            repository: parakeetUltraRepository,
            revision: parakeetUltraRevision
        )
    }

    nonisolated private static var parakeetArtifacts: [DictationModelArtifact] {
        [
            artifact("config.json", "44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a", 1),
            artifact("parakeet_vocab.json", "7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735", 1),
            artifact("Preprocessor.mlmodelc/analytics/coremldata.bin", "c9beeb989c8d66f8be11df59bc6df277ec76cee404f6865b46243835ef562f6d", 1),
            artifact("Preprocessor.mlmodelc/coremldata.bin", "dbde3f2300842c1fd51ef3ff948a0bcffe65ffd2dca10707f2509f32c1d65b1d", 1),
            artifact("Preprocessor.mlmodelc/metadata.json", "2a98699e22d279dd37fa1d238aeb1c6db1df0d6fad687775324157689d8f3acf", 1),
            artifact("Preprocessor.mlmodelc/model.mil", "4b8518a956450fec57f06c2a21bdffc26973f7f1fa6842fb38fe917f896b6b93", 1),
            artifact("Preprocessor.mlmodelc/weights/weight.bin", "129b76e3aeafa8afa3ea76d995b964b145fe83700d579f6ff42c4c38fa0968ea", 491_072),
            artifact("EncoderInt4.mlmodelc/analytics/coremldata.bin", "c296e0229ab5e32412fda92f8dcf47f0e63f0c34e343c0e2654f6c37649d2d79", 1),
            artifact("EncoderInt4.mlmodelc/coremldata.bin", "3e6539cd5d5f1c3bd5a01921cd94af85eab609d49d47e1436a16faac958754d6", 1),
            artifact("EncoderInt4.mlmodelc/metadata.json", "77cc9bf9b66724b1d8f10d10cc963894136c7f5768746df2967261bd75146423", 1),
            artifact("EncoderInt4.mlmodelc/model.mil", "e01525a428acf1c62ae952f6951c80d8608c1164394eed547fb37c03886510ff", 1),
            artifact("EncoderInt4.mlmodelc/weights/weight.bin", "6fcf5596562948c7482e116bdb3f364279bed970893b86737b67fe89f36367d9", 297_912_320),
            artifact("Decoder.mlmodelc/analytics/coremldata.bin", "4238c4e81ecd0dc94bd7dfbb60f7e2cc824107c1ffe0387b8607b72833dba350", 1),
            artifact("Decoder.mlmodelc/coremldata.bin", "18647af085d87bd8f3121c8a9b4d4564c1ede038dab63d295b4e745cf2d7fb99", 1),
            artifact("Decoder.mlmodelc/metadata.json", "a39e93cd8371b8ded92635c7804fcd0590f0d1dd9415c6d19a0484be073077d9", 1),
            artifact("Decoder.mlmodelc/model.mil", "ef2a0a281695398a62fde86ac269c68f73d5b578d7ed3b31f2ba91a2d1ea1f35", 1),
            artifact("Decoder.mlmodelc/weights/weight.bin", "48adf0f0d47c406c8253d4f7fef967436a39da14f5a65e66d5a4b407be355d41", 23_604_992),
            artifact("JointDecisionv3.mlmodelc/analytics/coremldata.bin", "26def4bf73dd56d29dee21c8ef97cb8969e62f6120ed1adc91e46828e2737b6c", 1),
            artifact("JointDecisionv3.mlmodelc/coremldata.bin", "f5fc08b741400f0088492c9e839418b1e18522f19cba28d361dd030c5f398342", 1),
            artifact("JointDecisionv3.mlmodelc/metadata.json", "d9307211b9a37e0f0ac260c7660b1571a3de25841035cfdf9b58fd40425f890f", 1),
            artifact("JointDecisionv3.mlmodelc/model.mil", "be60732943389a047175111a83f8839f3eb39d4803adafa828a0871b2f39818d", 1),
            artifact("JointDecisionv3.mlmodelc/weights/weight.bin", "4e0e63d840032f7f07ddb1d64446051166281e5491bf22da8a945c41f6eedb3e", 12_642_764),
        ]
    }

    nonisolated static var legacyParakeetArtifacts: [DictationModelArtifact] {
        let sharedArtifacts = parakeetArtifacts.filter { artifact in
            artifact.relativePath.hasPrefix("EncoderInt4.mlmodelc/") == false
                && artifact.relativePath.hasPrefix("JointDecisionv3.mlmodelc/") == false
        }

        return sharedArtifacts + [
            artifact("Encoder.mlmodelc/analytics/coremldata.bin", "42e638870d73f26b332918a3496ce36793fbb413a81cbd3d16ba01328637a105", 1),
            artifact("Encoder.mlmodelc/coremldata.bin", "d48034a167a82e88fc3df64f60af963ab3983538271175b8319e7d5720a0fb86", 1),
            artifact("Encoder.mlmodelc/metadata.json", "da24da9cca943fb29d7fa8e376d57fca7cb3aa08ca51b956b0b0e56813f087e9", 1),
            artifact("Encoder.mlmodelc/model.mil", "ed7b19156ca29fa7dfd6891deb9fda4b0e8893f68597c985d135736546a43808", 1),
            artifact("Encoder.mlmodelc/weights/weight.bin", "e2020f323703477a5b21d7c2d282c403e371afb5962e79877e3033e73ba6f421", 445_187_200),
            artifact("JointDecision.mlmodelc/analytics/coremldata.bin", "bc69ef031ed427e888b1f3889d13eb373655edd5ac9927de20b5dae281b636b7", 1),
            artifact("JointDecision.mlmodelc/coremldata.bin", "f56ded0404498e666ffcd84dda0c393924fc3581345ad03e41429ff560cb97b6", 1),
            artifact("JointDecision.mlmodelc/metadata.json", "3044edab5e4ee331d37cef7100074653c944a0e58184ab618aab183a0e0707bc", 1),
            artifact("JointDecision.mlmodelc/model.mil", "2cb084d7e0dc86ad3ddaa53a9631cdd5d97f19839218845b0e65ca065a4d1a5e", 1),
            artifact("JointDecision.mlmodelc/weights/weight.bin", "4e0e63d840032f7f07ddb1d64446051166281e5491bf22da8a945c41f6eedb3e", 12_642_764),
        ]
    }

    nonisolated private static func artifact(
        _ relativePath: String,
        _ sha256: String,
        _ progressTotalBytes: Int64,
        repository: String = parakeetRepository,
        revision: String = parakeetRevision
    ) -> DictationModelArtifact {
        var url = URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)")!
        for component in relativePath.split(separator: "/") {
            url.appendPathComponent(String(component), isDirectory: false)
        }

        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "download", value: "true")]

        return DictationModelArtifact(
            relativePath: relativePath,
            remoteURL: components.url!,
            expectedSHA256: sha256,
            progressTotalBytes: progressTotalBytes,
            retainedAfterInstall: true
        )
    }
}
