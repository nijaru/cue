import Foundation

enum Nano {
    static let revision = "e7abe35295a4d6e7cea3d8c81655f7223f10b31f"
    static let base = URL(string: "https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml/resolve/\(revision)/q8/")!

    static let files: [ModelFile] = [
        .init("cohere_cross_kv.mlmodelc/analytics/coremldata.bin", 243, "d0a57fa09e967b8dc6cf4c7eee3f18573851e5fad59f88ec8d9342c87e544393"),
        .init("cohere_cross_kv.mlmodelc/coremldata.bin", 708, "31d91870cebca71a254aaac74d610a9bfb5255a69e35314b0c4acaf1979fdf56"),
        .init("cohere_cross_kv.mlmodelc/metadata.json", 4245, "1a6b24a3e0a9061e104950c7cb67f4aba648f8318973b8477b7ed9abc6392bff"),
        .init("cohere_cross_kv.mlmodelc/model.mil", 22127, "3da561cffc85ae35d080fd3183a937de2d68f98b15a1b5904d47cc5bb928ed9f"),
        .init("cohere_cross_kv.mlmodelc/weights/weight.bin", 16781184, "9bb78b81803bcbf2e4d194dfebf2e84a96359fc56d94404bab3a80b661d328d7"),
        .init("cohere_decoder_cache_external_v5_int8.mlmodelc/analytics/coremldata.bin", 243, "d2db31cba9f1bce69328b494634b0e600c0d3edd6839821d4a143357711fafd3"),
        .init("cohere_decoder_cache_external_v5_int8.mlmodelc/coremldata.bin", 1351, "a9135d4ea66cc3b0458b91426fd82e574e973ce25ffeb974c14db90043fe8725"),
        .init("cohere_decoder_cache_external_v5_int8.mlmodelc/metadata.json", 11006, "2b476dae224f26b5ce2b997e81d6426283435165667e347132ac453c19870395"),
        .init("cohere_decoder_cache_external_v5_int8.mlmodelc/model.mil", 186523, "96d840cbd1117078d602cf2b6015b641f9369322c4acd78f0f2d3f693aed0f86"),
        .init("cohere_decoder_cache_external_v5_int8.mlmodelc/weights/weight.bin", 75859328, "1151b9245a6a68e1fd2479805e6032943ba20e9903d53ec54442602010cf728b"),
        .init("cohere_encoder_v3.mlmodelc/analytics/coremldata.bin", 243, "c467108ec9242bedfdc18019cd433fd7af1aeaeee579b1ca7282f7cb78cc0287"),
        .init("cohere_encoder_v3.mlmodelc/coremldata.bin", 758, "a8a91233101c67e7cf5b20651960075b78cb84ddfefe5ddcbf2ff364c1505192"),
        .init("cohere_encoder_v3.mlmodelc/metadata.json", 3600, "35483b73da322692e7900ed793e8aa8430a89da6bc436f021fee4d32a2e4a5ab"),
        .init("cohere_encoder_v3.mlmodelc/model.mil", 1276775, "f3e39a468d1056b3aaab655dc1d4a56fc51052c50f5ca75c647e4e72e7b1461a"),
        .init("cohere_encoder_v3.mlmodelc/weights/weight.bin", 359977728, "6c7432dab450c7ada136c3b7efaceaac68cbddfba32c0cf664b07e79c8229475"),
        .init("vocab.json", 322131, "43439bf10b6818ed8df748a119abd0c8bd8d4d783baf5fa470d3a16903311076"),
    ]
}

extension Ultra {
    static let revision = "95eaa59a39d4394f047a4dc5cce480388a60d1b6"
    static let base = URL(string: "https://huggingface.co/FluidInference/parakeet-ultra-coreml/resolve/\(revision)/")!

    // LFS object SHA-256 for binaries; SHA-256 of the resolved bytes for Git files.
    static let files: [ModelFile] = [
        .init("Decoder.mlmodelc/analytics/coremldata.bin", 243, "fe92b6cfaa012abd5248c0bc877832f19807015abffc60d87b8ccc8ccb48b3b5"),
        .init("Decoder.mlmodelc/coremldata.bin", 560, "3b06e66768f0df7e21795f50e2b29300e33eeb1a2579dc42c695279c2d308497"),
        .init("Decoder.mlmodelc/model.mil", 13110, "956f600207f88396017ca5c96cfa3acd5bfee60835a5b44b762e033a8fb28955"),
        .init("Decoder.mlmodelc/weights/weight.bin", 23604992, "02a0d219f281b9665bc10c8768649403b2eebbbf4b44c627041d948e0de11bb4"),
        .init("Encoder.mlmodelc/analytics/coremldata.bin", 243, "d87101d824d6723cf95304da33755c3c60e762663b9ef2b0c4bd0aa166a09a0d"),
        .init("Encoder.mlmodelc/coremldata.bin", 514, "397a84a4062f563cbc5f56077c674f09a61d85be5090f61d2f1932afb92ac0fe"),
        .init("Encoder.mlmodelc/model.mil", 1002653, "f5d601568a4171d99a314c0fe3f6bc67715da2623732a3fb566e050ea83e5848"),
        .init("Encoder.mlmodelc/weights/weight.bin", 594211328, "315ba01f33cadbf601d43ac7f5c86208b7aa75fdaa34705c9869d5abe3521c9b"),
        .init("JointDecisionv3.mlmodelc/analytics/coremldata.bin", 243, "68d38ca646aebafa7a9329e2efda50f5767c49e89fdb5f77f212072bb66f97c4"),
        .init("JointDecisionv3.mlmodelc/coremldata.bin", 592, "5e3af5a4ce686f6c237cadbd9284e10d333bc0e1546633cd0e430e6194044bc4"),
        .init("JointDecisionv3.mlmodelc/model.mil", 11777, "791b3c3cf3eb2079c84623fc880f6bba008d1366e5f8b03e9a8ed8bd4d7194a0"),
        .init("JointDecisionv3.mlmodelc/weights/weight.bin", 12642764, "3f310b85b82341c53ec383025ab094a4e462ee1c592e1ad7c6bfe39cff66ca25"),
        .init("Preprocessor.mlmodelc/analytics/coremldata.bin", 243, "c9beeb989c8d66f8be11df59bc6df277ec76cee404f6865b46243835ef562f6d"),
        .init("Preprocessor.mlmodelc/coremldata.bin", 486, "dbde3f2300842c1fd51ef3ff948a0bcffe65ffd2dca10707f2509f32c1d65b1d"),
        .init("Preprocessor.mlmodelc/metadata.json", 2841, "2a98699e22d279dd37fa1d238aeb1c6db1df0d6fad687775324157689d8f3acf"),
        .init("Preprocessor.mlmodelc/model.mil", 28181, "4b8518a956450fec57f06c2a21bdffc26973f7f1fa6842fb38fe917f896b6b93"),
        .init("Preprocessor.mlmodelc/weights/weight.bin", 491072, "129b76e3aeafa8afa3ea76d995b964b145fe83700d579f6ff42c4c38fa0968ea"),
        .init("parakeet_vocab.json", 151122, "7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735"),
    ]
}
