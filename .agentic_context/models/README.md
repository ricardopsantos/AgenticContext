# Embedding model for semantic search (R62)

`bge-small-en-v1.5-f16.gguf` (67 MB, 384 dimensions): the model `scripts/semantic.sh` uses by default, kept here so an
install needs no download. Only semantic search uses it (part of every `memory-find.sh` search once installed; `--no-semantic` leaves it out); keyword search never needs it.

- Model family: BAAI General Embedding, small English: https://huggingface.co/BAAI/bge-small-en
- This file is v1.5 of it (BAAI's improved release, same size and use): https://huggingface.co/BAAI/bge-small-en-v1.5
- GGUF conversion (f16, what llama.cpp reads): https://huggingface.co/CompendiumLabs/bge-small-en-v1.5-gguf
- sha256: f0b2fef971e8366438bfd2d9aefea1b0115919389448806d290237f638bae999
- License: MIT (BAAI)
- A copy of this folder without the .gguf (the public release): the installer downloads it when you choose semantic
  search, from revision `d32f8c040ea3b516330eeb75b72bcc2d3a780ab7` of the GGUF repository above, and checks the sha256 (system R70).

Runtime: `llama-embedding` from llama.cpp (https://github.com/ggml-org/llama.cpp) and python3 with numpy.
Another model: set `AGENTIC_EMBED_MODEL` to its .gguf; the vectors rebuild by themselves when the model name changes.
