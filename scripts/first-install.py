# Runs once inside "odoo shell", right after the first install.
# A new Odoo has the login admin/admin. Replace it before anyone can reach it.
import os

env.ref("base.user_admin").password = os.environ["ODOO_ADMIN_PASSWORD"]  # noqa: F821
params = env["ir.config_parameter"].sudo()  # noqa: F821
params.set_param("web.base.url", os.environ["PUBLIC_URL"])
params.set_param("web.base.url.freeze", "True")
env.cr.commit()  # noqa: F821
print("FIRST_INSTALL_OK")
