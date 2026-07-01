# Model Assets

Download these two files from Hugging Face and place them here before building:

1. **model.onnx** (~23 MB)
   - URL: https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/onnx/model.onnx
   - `curl -L -o model.onnx "https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/onnx/model.onnx"`

2. **vocab.txt**
   - URL: https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/vocab.txt
   - `curl -L -o vocab.txt "https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2/resolve/main/vocab.txt"`

Both files are referenced as MauiAsset in the csproj and loaded at runtime via `FileSystem.OpenAppPackageFileAsync("model/model.onnx")`.

These files are excluded from git via .gitignore (binary + large file). Add them to your local working tree before running a build.
