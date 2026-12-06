#!/usr/bin/env python3
"""Fetch upstream submodules at the exact TP Play source revisions."""
from pathlib import Path
import subprocess
ROOT=Path(__file__).resolve().parents[1]/'vendor/tp-play'
DEPS={
 'third-party/nanopb':('nanopb/nanopb','cad3c18ef15a663e30e3e43e3a752b66378adec1'),
 'third-party/curl':('curl/curl','b1ef0e1a01c0bb6ee5367bd9c186a603bde3615a'),
 'third-party/jerasure':('streetpea/jerasure','505ccb4bc69eee8d7ea40a6089a056b99671134f'),
 'third-party/gf-complete':('streetpea/gf-complete','fa54a4670a5705c84abf6c24b92b0cd479625478'),
 'test/munit':('nemequ/munit','439de4a9b136bc3b5163e73d4caf37c590bef875')
}
for path,(repo,sha) in DEPS.items():
 dest=ROOT/path
 dest.mkdir(parents=True,exist_ok=True)
 def git(*args):subprocess.run(['git','-C',str(dest),*args],check=True)
 if not (dest/'.git').exists():
  git('init');git('remote','add','origin','https://github.com/'+repo+'.git')
 git('fetch','--depth','1','origin',sha);git('checkout','--detach',sha)
