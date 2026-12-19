// Reviewed Hugging Face model metadata only. Each 64-digit hash is a SHA-256
// LFS oid. The remaining files use Git blob IDs (including the blob header).
struct Asset {
    let path: String
    let size: Int64
    let digest: String
    init(_ path: String, _ size: Int64, _ digest: String) {
        self.path = path
        self.size = size
        self.digest = digest
    }
}

struct ModelSource {
    let repository: String
    let revision: String
    let prefix: String
    let destination: String
    let files: [Asset]

    static let whisper = ModelSource(
        repository: "argmaxinc/whisperkit-coreml", revision: "0f63a7800b00dd0226abd051b906c246e1907482",
        prefix: "openai_whisper-large-v3-v20240930_626MB/", destination: "speech/whisper",
        files: [
            Asset("AudioEncoder.mlmodelc/analytics/coremldata.bin", 243, "56793886ab1adb9ca8a4e335efbe8af6640f40d958ab2d29c3ad2d7d6f712e95"),
            Asset("AudioEncoder.mlmodelc/coremldata.bin", 348, "ffa9eb76e8e9d9be75a4d527e5249e61d67fd43081c5aa110fd24efa6c8c5ea3"),
            Asset("AudioEncoder.mlmodelc/metadata.json", 1922, "7ecaaec9b1af60d12a5b4701f6a14ba2396ace53"),
            Asset("AudioEncoder.mlmodelc/model.mil", 934263, "0201c413869fdb60610817722f392dc064986105"),
            Asset("AudioEncoder.mlmodelc/weights/weight.bin", 421968768, "e4740fa28ed65907af754af893dfce98473fafb84dd8d718ad346985fe7678c1"),
            Asset("MelSpectrogram.mlmodelc/analytics/coremldata.bin", 243, "c5be419f8622083ac7046306400643539f0e7577c843448c36defc090d41e7ce"),
            Asset("MelSpectrogram.mlmodelc/coremldata.bin", 329, "2bfc12cffc2e45e039c7a18f384f09adffb72c182fcd93f9413d405d1a6c1130"),
            Asset("MelSpectrogram.mlmodelc/metadata.json", 1850, "fa0c2e5993006c311ba50d307cf563ae10a16b5f"),
            Asset("MelSpectrogram.mlmodelc/model.mil", 10143, "16b67b0978ac178a7540e8520915d2473d4bae03"),
            Asset("MelSpectrogram.mlmodelc/weights/weight.bin", 373376, "009d9fb8f6b589accfa08cebf1c712ef07c3405229ce3cfb3a57ee033c9d8a49"),
            Asset("TextDecoder.mlmodelc/analytics/coremldata.bin", 243, "3913b8c9716b284a917cf3744f4d415f2a05e2b910594a14c6cc10092284d3f8"),
            Asset("TextDecoder.mlmodelc/coremldata.bin", 633, "3faabaf66930e66956d8291d0ff485fb382496e30a91a7185548b9b898ce90a9"),
            Asset("TextDecoder.mlmodelc/metadata.json", 4924, "457b227f0ab00cd435c8dfbceb229af8559796af"),
            Asset("TextDecoder.mlmodelc/model.mil", 217177, "1f1a12d6391f6d2d4e98ebaedc88da513460296c"),
            Asset("TextDecoder.mlmodelc/weights/weight.bin", 203199860, "d69700903d518ada33170ab77faaaf464496fb9ff65752c6d5a6109aa2fb02db"),
            Asset("config.json", 1149, "f6c3db01a3124f90b3bfbf3d58e47ba5de1f5ccd"),
            Asset("generation_config.json", 2767, "a023f6f947b0fc4ab7a2986a1c23b014836ec720"),
        ])

    static let tokenizer = ModelSource(
        repository: "openai/whisper-large-v3", revision: "06f233fe06e710322aca913c1bc4249a0d71fce1",
        prefix: "", destination: "speech/tokenizer",
        files: [
            Asset("added_tokens.json", 34648, "1b33526d33aaa60d79f78ae8651dae50b730185a"),
            Asset("config.json", 1272, "14c6c8cf48b64ebb1cb8b637e2b0fab3a9774972"),
            Asset("merges.txt", 493869, "6038932a2a1f09a66991b1c2adae0d14066fa29e"),
            Asset("special_tokens_map.json", 2072, "3c18e97162d572f2b1d62e7e1c7b805f1be11dbe"),
            Asset("tokenizer.json", 2480617, "3a5e2ba63acdcac9a19ba56cf9bd27f185bfff61"),
            Asset("tokenizer_config.json", 282843, "06ffdc8308eae6bb7bd1fdd81e94b0a881a539ab"),
            Asset("vocab.json", 1036558, "0f3456460629e21d559c6daa23ab6ce3644e8271"),
        ])

    static let speakers = ModelSource(
        repository: "argmaxinc/speakerkit-coreml", revision: "556fc52a13327837688f02289457cded017802e9",
        prefix: "", destination: "voices",
        files: [
            Asset("speaker_clusterer/pyannote-v4/W32A32/PldaProjector.mlmodelc/analytics/coremldata.bin", 243, "3e13c8f4df77ea27cbbcdd6d083c63f5e7b3f32566cc5bf223fab92d40b81b8b"),
            Asset("speaker_clusterer/pyannote-v4/W32A32/PldaProjector.mlmodelc/coremldata.bin", 327, "6f6820ccf221d4cc7c107101d0ae4d716eb224e4fdffaf8f7ca36af70ae64c40"),
            Asset("speaker_clusterer/pyannote-v4/W32A32/PldaProjector.mlmodelc/metadata.json", 1766, "7f62e72b27bd0709860ef2dcbaeb18750348ec36"),
            Asset("speaker_clusterer/pyannote-v4/W32A32/PldaProjector.mlmodelc/model.mil", 8128, "860a885a2b6a461570d8580c4ef8bb32f74be725"),
            Asset("speaker_clusterer/pyannote-v4/W32A32/PldaProjector.mlmodelc/weights/weight.bin", 199040, "a1dbbb651a0a67fcfe5334672f459df090fa960917a6ee3a5423245a7ab92ced"),
            Asset("speaker_embedder/pyannote-v3/W16A16/SpeakerEmbedder.mlmodelc/analytics/coremldata.bin", 243, "17d567af44a172e09251880ccdb8bca4431a2ebdeaf0167fb033dc5d03654c31"),
            Asset("speaker_embedder/pyannote-v3/W16A16/SpeakerEmbedder.mlmodelc/coremldata.bin", 370, "a45c627a63eb0a24cfbdb5baf7bca25b6755170841cc62c026f1522fedcdafb6"),
            Asset("speaker_embedder/pyannote-v3/W16A16/SpeakerEmbedder.mlmodelc/metadata.json", 2291, "ec045f12872eb0849fda578a7eab158a28e8f352"),
            Asset("speaker_embedder/pyannote-v3/W16A16/SpeakerEmbedder.mlmodelc/model.mil", 443622, "6316bb77b267aee6ed4420af5e21cc1528b5fbca"),
            Asset("speaker_embedder/pyannote-v3/W16A16/SpeakerEmbedder.mlmodelc/weights/weight.bin", 13264960, "6dba18a57a81b1e872802ca4def29541bb7900ccff430d9b2040092cadd7d688"),
            Asset("speaker_embedder/pyannote-v3/W16A16/SpeakerEmbedderPreprocessor.mlmodelc/analytics/coremldata.bin", 243, "ce9bef9fb3125a5401300b5c5998c5d8f211094692cae780645d3e2757410f2c"),
            Asset("speaker_embedder/pyannote-v3/W16A16/SpeakerEmbedderPreprocessor.mlmodelc/coremldata.bin", 330, "b4ebd0b9ce5a84768672663aff426eb19f9648d4b9f74286f0e19fc753ad76ba"),
            Asset("speaker_embedder/pyannote-v3/W16A16/SpeakerEmbedderPreprocessor.mlmodelc/metadata.json", 1979, "c02bf57b58519e991a1763545a5790d0066187b8"),
            Asset("speaker_embedder/pyannote-v3/W16A16/SpeakerEmbedderPreprocessor.mlmodelc/model.mil", 14224, "37391f6a0a980f0fb0da50b729dd76ae9cfd3d07"),
            Asset("speaker_embedder/pyannote-v3/W16A16/SpeakerEmbedderPreprocessor.mlmodelc/weights/weight.bin", 2181696, "5f2c284bd22f1f7ab76901c1c6e57f82d4ebbf057fa0b924aad057f124f77a89"),
            Asset("speaker_embedder/pyannote-v3/W8A16/SpeakerEmbedder.mlmodelc/analytics/coremldata.bin", 243, "ba8405dfc9b9348ade705e052888b4bdc7fb8d079ef3ff71108a5f692d0209f2"),
            Asset("speaker_embedder/pyannote-v3/W8A16/SpeakerEmbedder.mlmodelc/coremldata.bin", 370, "1597d6c037ac52436b5c2e1abc47e6c68483c19eeac75267dfb8795a78ec07c5"),
            Asset("speaker_embedder/pyannote-v3/W8A16/SpeakerEmbedder.mlmodelc/metadata.json", 2367, "9cba75642fae5eb180fb875a4c33ed994d1b8562"),
            Asset("speaker_embedder/pyannote-v3/W8A16/SpeakerEmbedder.mlmodelc/model.mil", 451487, "10e869fd4cb6b96bdf378ad7b9a0d965182d152e"),
            Asset("speaker_embedder/pyannote-v3/W8A16/SpeakerEmbedder.mlmodelc/weights/weight.bin", 6661888, "a02861969f47cf3a67e3b0d276e54b3c8bc3a6e43d40d77d1cccbd57da0e5795"),
            Asset("speaker_embedder/pyannote-v3/W8A16/SpeakerEmbedderPreprocessor.mlmodelc/analytics/coremldata.bin", 243, "ce9bef9fb3125a5401300b5c5998c5d8f211094692cae780645d3e2757410f2c"),
            Asset("speaker_embedder/pyannote-v3/W8A16/SpeakerEmbedderPreprocessor.mlmodelc/coremldata.bin", 330, "b4ebd0b9ce5a84768672663aff426eb19f9648d4b9f74286f0e19fc753ad76ba"),
            Asset("speaker_embedder/pyannote-v3/W8A16/SpeakerEmbedderPreprocessor.mlmodelc/metadata.json", 1979, "c02bf57b58519e991a1763545a5790d0066187b8"),
            Asset("speaker_embedder/pyannote-v3/W8A16/SpeakerEmbedderPreprocessor.mlmodelc/model.mil", 14224, "37391f6a0a980f0fb0da50b729dd76ae9cfd3d07"),
            Asset("speaker_embedder/pyannote-v3/W8A16/SpeakerEmbedderPreprocessor.mlmodelc/weights/weight.bin", 2181696, "5f2c284bd22f1f7ab76901c1c6e57f82d4ebbf057fa0b924aad057f124f77a89"),
            Asset("speaker_segmenter/pyannote-v3/W32A32/SpeakerSegmenter.mlmodelc/analytics/coremldata.bin", 243, "42e2434809899abce6a3947f4f3b1365af7c8d3762e4c4bfc0df886f1dca8347"),
            Asset("speaker_segmenter/pyannote-v3/W32A32/SpeakerSegmenter.mlmodelc/coremldata.bin", 497, "ed53832ecc7af1c0eb6bc1bc8a475c369d6103ea08f21a40302a57f06966c6c8"),
            Asset("speaker_segmenter/pyannote-v3/W32A32/SpeakerSegmenter.mlmodelc/metadata.json", 3674, "66914365a7ef4cec907ef82e829ac2b20ad33163"),
            Asset("speaker_segmenter/pyannote-v3/W32A32/SpeakerSegmenter.mlmodelc/model.mil", 178974, "a107a322375eeabf72a1f71ba6c7a383bb1cc366"),
            Asset("speaker_segmenter/pyannote-v3/W32A32/SpeakerSegmenter.mlmodelc/weights/weight.bin", 5760346, "1584619d1180ef89807b66c2c96605720365c02d4fbdcc9be02bbad91d188128"),
            Asset("speaker_segmenter/pyannote-v3/W8A16/SpeakerSegmenter.mlmodelc/analytics/coremldata.bin", 243, "40637aa0cb2a073bc303c7ca9ee79da35fa81d2cad1ead180e93b134005b95de"),
            Asset("speaker_segmenter/pyannote-v3/W8A16/SpeakerSegmenter.mlmodelc/coremldata.bin", 497, "6c356ed983b2a3332ce51299ca0f9747a35cb6c2a67b0ac24c69dbef3f989634"),
            Asset("speaker_segmenter/pyannote-v3/W8A16/SpeakerSegmenter.mlmodelc/metadata.json", 3757, "8c71ca244a2d67d993ac9c2a6aa2dafd97a9522c"),
            Asset("speaker_segmenter/pyannote-v3/W8A16/SpeakerSegmenter.mlmodelc/model.mil", 193092, "158ce216548ccddd75173c13609948457715cc92"),
            Asset("speaker_segmenter/pyannote-v3/W8A16/SpeakerSegmenter.mlmodelc/weights/weight.bin", 1520986, "75ff1725ef4e58dacf9176466ec274a8a13a6132c296d6b571fb78ddad5455c4"),
        ])

    static let qwen = ModelSource(
        repository: "mlx-community/Qwen3-4B-Instruct-2507-4bit", revision: "50d427756c6b1b2fe0c0a10f67fbda1fc8e82c1b",
        prefix: "", destination: "summary",
        files: [
            Asset("added_tokens.json", 707, "b54f9135e44c1e81047e8d05cb027af8bc039eed"),
            Asset("chat_template.jinja", 4040, "a18870ad4ba26ac6c43758fc506c1bb6ff206bb4"),
            Asset("config.json", 938, "ce8b8eccd1cdf6d8a30767f58e8ff858dd15eab5"),
            Asset("generation_config.json", 238, "432531a002c181a19de338313d2375e9d7494d7e"),
            Asset("merges.txt", 1671853, "31349551d90c7606f325fe0f11bbb8bd5fa0d7c7"),
            Asset("model.safetensors", 2263022417, "2a73c6c248601ab904e035548abd8e6abb65ea27dcb5f342fb0a8910eb44173f"),
            Asset("model.safetensors.index.json", 63964, "4741a210f9920c2949ca73bbb2a7ce9583e7fd83"),
            Asset("special_tokens_map.json", 613, "ac23c0aaa2434523c494330aeb79c58395378103"),
            Asset("tokenizer.json", 11422654, "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4"),
            Asset("tokenizer_config.json", 5440, "474bbcd82077828bdec32b8dbc1826cdff2a792a"),
            Asset("vocab.json", 2776833, "4783fe10ac3adce15ac8f358ef5462739852c569"),
        ])
}
