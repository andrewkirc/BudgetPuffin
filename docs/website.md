# BudgetPuffin website

[Open the source](../site/index.html) · [Screenshot index](screenshots.md) · [App build and release guide](../Distribution.md)

The coming-soon page is a self-contained static site. Open `site/index.html` in a browser. It also works under a GitHub Pages project path. It makes no API requests and includes no analytics, credentials, signup form or app binaries.

| Location | Purpose |
| --- | --- |
| [site/index.html](../site/index.html) | Copy, platform controls, tour, sample forecast, privacy and availability |
| [site/styles.css](../site/styles.css) | Responsive layout, system preferences and interaction states |
| [site/app.js](../site/app.js) | Device switching, screen descriptions, zoom, swipe, keyboard navigation and the June forecast |
| [site/screens](../site/screens) | Native sample screenshots shared by the tour, gallery and README |
| [site/assets](../site/assets) | Coastal illustration and puffin paths adapted from [Coast.swift](../Coast.swift), plus [Fraunces](https://fontsource.org/fonts/fraunces) from Fontsource 5.3.2 under the [SIL Open Font License](../site/assets/fonts/OFL.txt) |
| [Editorial renders](../Editorial%20renders) | Original prototype images kept for comparison, outside the website |

## Check a change

Run these from the app repository root.

```sh
node --check site/app.js
python3 Tests/test_site.py
```

The test compares the tour to the native page list, verifies the screenshot set, inspects image sizes, detects duplicates and checks local links. Review every new image visually as well. Show only fictional data. Keep the sample receipts, screenshots and bank setup free of identifying details.

Switch between Mac, iPhone and iPad on a narrow and a wide screen. Step through the pages, enlarge a screenshot, switch pages with the arrow keys and dismiss with Escape. Verify the sample transfer takes the June 21 low from −$510 to $0 and that resetting it restores the shortfall. The chart uses June balances from `Plan.demo.daily` and never reads a personal budget.

## Publishing boundary

The [coming-soon site](https://budgetpuffin.com/) publishes only the contents of [site](../site). The GitHub link opens the app's source, while test packages and internal notes stay outside the site. Publishing the site does not create a version tag or release.

Pages serves the root of the `gh-pages` branch. To refresh it from a reviewed, committed version, run the checks above, then run the following from the repository root.

```sh
git subtree push --prefix=site origin gh-pages
```

The [custom domain](https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/managing-a-custom-domain-for-your-github-pages-site) is `budgetpuffin.com`. Keep [CNAME](../site/CNAME) in sync with GitHub Pages. Cloudflare serves four A records and four AAAA records for the root domain. The `www` CNAME points to `andrewkirc.github.io`. All nine records are DNS-only so GitHub Pages handles HTTPS and redirects. Keep the GitHub Pages domain configured while the DNS records point to GitHub.
