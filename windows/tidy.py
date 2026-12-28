"""Takes the build folder of the prebuilt llvm-mingw libraries out of an EXE. Same length, nothing else changes."""
import pathlib, sys
exe = pathlib.Path(sys.argv[1])
data = exe.read_bytes()
old = b"/" + b"Users/runner/work/llvm-mingw/llvm-mingw/"
exe.write_bytes(data.replace(old, b"llvm-mingw".ljust(len(old), b"/")))
