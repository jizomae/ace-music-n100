"""Run an official converter unchanged, but spool tensors to disk instead of RAM.

usage: python lowmem_convert.py CONVERTER.py [converter args...]
"""

import functools
import runpy
import sys
from pathlib import Path

import gguf

gguf.GGUFWriter = functools.partial(gguf.GGUFWriter, use_temp_file=True)

script = Path(sys.argv[1]).resolve()
sys.argv = [str(script), *sys.argv[2:]]
sys.path.insert(0, str(script.parent))
runpy.run_path(str(script), run_name="__main__")
