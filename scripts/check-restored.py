# Runs inside "odoo shell" on a restored copy. Only reads.
# Odoo names each uploaded file after its SHA-1, so we can check the content.
import hashlib
import os

files = env["ir.attachment"].sudo().with_context(active_test=False)  # noqa: F821
env.cr.execute(  # noqa: F821
    "SELECT DISTINCT store_fname FROM ir_attachment WHERE store_fname IS NOT NULL"
)
names = [row[0] for row in env.cr.fetchall()]  # noqa: F821
bad = []
for name in names:
    path = files._full_path(name)
    if not os.path.isfile(path):
        bad.append(f"missing {name}")
        continue
    with open(path, "rb") as handle:
        if hashlib.sha1(handle.read()).hexdigest() != os.path.basename(name):
            bad.append(f"damaged {name}")

for model in ("res.users", "fleetops.vehicle", "fleetops.driver", "fleetops.shipment"):
    count = env[model].sudo().with_context(active_test=False).search_count([])  # noqa: F821
    print(f"restored {model}: {count}")
print(f"restored files: {len(names)}")
print("\n".join(bad) if bad else "RESTORE_OK")
