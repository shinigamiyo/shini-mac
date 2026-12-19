// One job per process. Only the model path and task type are passed in argv.
// Nothing from the meeting is logged or written to disk.
#include "llama.h"
#include <algorithm>
#include <iostream>
#include <memory>
#include <string>
#include <vector>

static const char * minutes = R"gbnf(
root ::= "{" ws "\"overview\"" sep str "," ws "\"topics\"" sep "[" ws (topic ("," ws topic)*)? "]" ws "," ws "\"questions\"" sep "[" ws (str ("," ws str)*)? "]" ws "," ws "\"decisions\"" sep "[" ws (item ("," ws item)*)? "]" ws "}"
topic ::= "{" ws "\"title\"" sep str "," ws "\"detail\"" sep str "}" ws
item ::= "{" ws "\"kind\"" sep ("\"task\"" | "\"agreement\"") ws "," ws "\"topic\"" sep str "," ws "\"action\"" sep str "," ws "\"owner\"" sep str "," ws "\"due\"" sep str "," ws "\"line\"" sep ("0" | [1-9] [0-9]{0,5}) ws "}" ws
sep ::= ws ":" ws
str ::= "\"" ([^"\\\x7F\x00-\x1F] | "\\" (["\\bfnrt/] | "u" [0-9a-fA-F]{4}))* "\"" ws
ws ::= [ \t\n\r]{0,4}
)gbnf";

template<class T, void (*destroy)(T*)>
using owned = std::unique_ptr<T, decltype(destroy)>;

static int run(const char * path, const std::string & mode) {
    std::string input(std::istreambuf_iterator<char>(std::cin), {});
    if (input.empty() || input.size() > 512*1024) return 2;
    auto params = llama_model_default_params();
    params.n_gpu_layers = 99;
    owned<llama_model, llama_model_free> model(llama_model_load_from_file(path, params), llama_model_free);
    if (!model) return 3;
    auto vocab = llama_model_get_vocab(model.get());
    const int count = -llama_tokenize(vocab, input.data(), input.size(), nullptr, 0, false, true);
    const int limit = mode == "minutes" ? 3500 : 2048;
    if (count < 1 || count + limit > std::min(24576, llama_model_n_ctx_train(model.get()))) return 4;
    std::vector<llama_token> ids(count);
    if (llama_tokenize(vocab, input.data(), input.size(), ids.data(), count, false, true) != count) return 3;
    auto cp = llama_context_default_params();
    cp.n_ctx = count + limit;
    cp.n_batch = 512;
    cp.n_ubatch = 512;
    owned<llama_context, llama_free> ctx(llama_init_from_model(model.get(), cp), llama_free);
    if (!ctx) return 5;
    owned<llama_sampler, llama_sampler_free> sampler(llama_sampler_chain_init(llama_sampler_chain_default_params()), llama_sampler_free);
    if (mode == "minutes") {
        auto grammar = llama_sampler_init_grammar(vocab, minutes, "root");
        if (!grammar) return 6;
        llama_sampler_chain_add(sampler.get(), grammar);
    }
    llama_sampler_chain_add(sampler.get(), llama_sampler_init_greedy());
    owned<llama_batch_ext, llama_batch_ext_free> batch(llama_batch_ext_init(ctx.get()), llama_batch_ext_free);
    int position = 0;
    auto decode = [&](const llama_token * tokens, int n) {
        llama_batch_ext_clear(batch.get());
        for (int i = 0; i < n; ++i) {
            const auto idx = llama_batch_ext_add_token(batch.get(), 0, tokens[i]);
            if (idx < 0) return false;
            const llama_pos pos = position++;
            llama_batch_ext_set_pos(batch.get(), idx, &pos);
        }
        llama_batch_ext_set_output_logits(batch.get(), n-1, true);
        return llama_process(ctx.get(), LLAMA_PROCESS_TYPE_DECODE, batch.get()) == 0;
    };
    while (position < count) {
        if (!decode(ids.data() + position, std::min(512, count - position))) return 5;
    }
    std::string answer;
    if (mode == "check") return 0;
    for (int i = 0; i < limit; ++i) {
        auto token = llama_sampler_sample(sampler.get(), ctx.get(), -1);
        if (llama_vocab_is_eog(vocab, token)) {
            if (answer.empty()) return 6;
            if (mode != "chat") std::cout << answer;
            return 0;
        }
        char piece[1024];
        int n = llama_token_to_piece(vocab, token, piece, sizeof(piece), 0, false);
        if (n < 0) return 6;
        answer.append(piece, n);
        if (mode == "chat") std::cout.write(piece, n).flush();
        if (!decode(&token, 1)) return 5;
    }
    return 7;
}

int main(int argc, char ** argv) {
    if (argc != 3) return 2;
    llama_backend_init();
    const int status = run(argv[1], argv[2]);
    llama_backend_free();
    return status;
}
