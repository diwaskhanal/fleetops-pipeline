# What was tested

Run on 25 and 26 December 2026 on a Mac with an ARM processor and Docker Desktop.
Each line can be repeated with the command shown. On 26 December, with FleetOps
commit `8b7b035`: the first start, the FleetOps tests, the bad releases and the scan.
The others used the older commit `7ebf284`.

## Proven on the real running stack

| What | Result | Command |
|---|---|---|
| Fresh start from nothing | Site answered after about 95 seconds | `make up` |
| FleetOps tests in the release image | 202 tests, 0 failed | `make test-addon` |
| Prometheus | All 9 targets up | Prometheus page, Status > Targets |
| Dashboard | Every panel had data | Grafana |
| Alert on purpose: database stopped | DatabaseDown fired after 87 seconds, and cleared after the database came back. SiteDown was hidden behind it, as intended | `tests/e2e/alert.sh` |
| Restore into a new database | A deleted vehicle and its uploaded file came back. The live data was not touched | `tests/e2e/restore.sh` |
| Restore over the live data | The deleted vehicle was back on the site | same |
| Restore drill | Opened with Odoo, all 19 uploaded files matched their checksums | `make drill` |
| Bad release 1: crashes during the update | Undone by itself, no data lost | `tests/e2e/bad-release.sh` |
| Bad release 2: changes the database, then the login page crashes | Undone by itself, database change included, no data lost | same |
| Going back by hand | Works with today's data and with the old data | `tests/e2e/rollback.sh` |
| Release over SSH, and HTTPS | An empty pretend server got a first and a second release. HTTPS worked, and HTTP sent visitors to it | `tests/e2e/remote-deploy.sh` |
| Security scan | 0 critical, 2 high, 0 passwords in the image | `make scan` |
| Release time | 49 seconds, almost all of it with the site offline | `scripts/deploy.sh` |

## Proven on GitHub

- On every push: the file checks, the script tests, the image for Intel/AMD, all
  202 FleetOps tests on that image, and the security scan.
- From `main`, the tested image is published to GitHub's registry.
- Dependabot proposes updates. Its jump to Odoo 20 was refused: FleetOps is made for 19.

## Proven without the stack

- 26 script tests with a fake `docker`. To check the tests themselves, three
  safety steps were removed on purpose (rollback, checksum, clean-up). Each time
  the matching test failed.
- Alert rules, with made-up numbers.
- The message for Discord: a stand-in for Discord received it in the right form.
- The workflow files pass `actionlint` and the security checker `zizmor`.

## Not proven yet

These need GitHub, a real server or a real domain:

- A server downloading the image from GitHub's registry.
- The Deploy workflow with real secrets. The script it calls was tested against
  a container that played the server, on the same Docker as this computer.
- A public HTTPS certificate. Local HTTPS used a certificate signed by Caddy itself.
- A release of the Intel/AMD image. GitHub builds and tests it, but releases were
  only done with the ARM one.
- Discord itself.
- Use by many people at once. No load test was done.

## Problems found and fixed while testing and reviewing

- cAdvisor said it was healthy but reported no containers, because it could not
  reach containerd. Only the dashboard picture showed it. There is now an alert for it.
- An update that was cut off half way could be mistaken for a first install.
  Now it is treated as a site with real data.
- The FleetOps tests used another database name than the live site. The image
  refused it, so 84 page tests failed on the first run on GitHub. They now use the
  live name, in a throwaway database.
- Every planned release set off the SiteDown alert. Releases now mute it.
