#!/usr/bin/env python3
"""Post a file as a comment on the commit being built (GitHub Actions only).

usage: ci_comment.py <markdown-file>
Needs GH_TOKEN, GITHUB_REPOSITORY and GITHUB_SHA in the environment. Used by CI so the result of
each step survives when the self-hosted runner (a laptop) falls asleep before the job ends.
"""
import json
import os
import sys
import urllib.request

body = open(sys.argv[1], encoding="utf-8", errors="replace").read()[:60000]
request = urllib.request.Request(
    "https://api.github.com/repos/%s/commits/%s/comments" % (os.environ["GITHUB_REPOSITORY"], os.environ["GITHUB_SHA"]),
    data=json.dumps({"body": body}).encode(),
    headers={"Authorization": "Bearer " + os.environ["GH_TOKEN"], "Accept": "application/vnd.github+json"},
    method="POST",
)
with urllib.request.urlopen(request, timeout=20) as response:
    print("comment posted:", response.status)
