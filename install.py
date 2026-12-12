#!/usr/bin/env python3
"""Install this extension: the branch-review skill and its Stop hook script.

The configuration below states what gets installed; the engine lives in the
vendored extension-installer submodule. See ARCHITECTURE.md there. The Stop
hook fires through the skill's own frontmatter, whose command points at the
installed hook path — see the hooks block in SKILL.md.
"""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent / "vendor" / "extension-installer"))
import installer

CONFIG = {
    "name": "branch-review",
    "entries": [
        {"kind": "skill", "source": "."},
        {"kind": "hook", "source": "hooks/ensure-review-specs.sh", "name": "ensure-review-specs.sh"},
    ],
}

raise SystemExit(installer.main(extension_root=Path(__file__).resolve().parent, config=CONFIG))
