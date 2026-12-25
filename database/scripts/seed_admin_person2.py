#!/usr/bin/env python3
import os
import sys

# Forward to server/scripts/seed_admin_person2.py
script_dir = os.path.dirname(os.path.abspath(__file__))
project_dir = os.path.abspath(os.path.join(script_dir, "../.."))
server_script = os.path.join(project_dir, "server", "scripts", "seed_admin_person2.py")

if __name__ == "__main__":
    import subprocess
    sys.exit(subprocess.call([sys.executable, server_script]))
