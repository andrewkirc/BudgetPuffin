# BudgetPuffin website

[Open the source](../site/public/index.html) · [Screenshot index](screenshots.md) · [App build and release guide](distribution.md)

The coming-soon page is a self-contained static site. Open `site/public/index.html` in a browser. It also works under a GitHub Pages project path. It makes no API requests and includes no analytics, credentials, signup form or app binaries.

| Location | Purpose |
| --- | --- |
| [site/public/index.html](../site/public/index.html) | Copy, platform controls, tour, sample forecast, privacy and availability |
| [site/public/styles.css](../site/public/styles.css) | Responsive layout, system preferences and interaction states |
| [site/public/app.js](../site/public/app.js) | Film playback, device switching, screen descriptions, zoom, swipe, keyboard navigation and the June forecast |
| [site/public/media](../site/public/media) | Paper Coast in [HD](../site/public/media/paper-coast.mp4) and [4K](../site/public/media/paper-coast-4k.mp4) with [English captions](../site/public/media/paper-coast.vtt) |
| [site/public/screens](../site/public/screens) | Native sample screenshots shared by the tour, gallery and README |
| [site/public/assets](../site/public/assets) | Coastal illustration and puffin paths adapted from [Coast.swift](../app/Sources/App/Coast.swift), plus [Fraunces](https://fontsource.org/fonts/fraunces) from Fontsource 5.3.2 under the [SIL Open Font License](../site/public/assets/fonts/OFL.txt) |
| [Prototype captures](archive/prototype-renders) | Original prototype images kept for comparison, outside the website |

## Film

**Get a sneak peek** opens the 30-second Paper Coast film in 1080p (7.8 MB). The page requests no video on initial load. Only selecting **4K** requests the 46 MB version. Both files use fast-start H.264 MP4, 24 fps and stereo AAC with the same English narration. Keep the duration and cue timing in sync when replacing either file. Update the file sizes on the quality buttons as needed.

With JavaScript disabled the link opens the HD file directly. Test the caption track over HTTP or HTTPS because browsers can block separate captions on local file URLs.

## Check a change

Run these from the app repository root.

```sh
node --check site/public/app.js
python3 site/tests/test_site.py
```

The test compares the tour to the native page list, verifies the screenshot set, inspects image sizes, detects duplicates and checks local links. It also checks the film controls, captions, fast-start headers and HD size budget. Review every new image visually as well. Show only fictional data. Keep the sample receipts, screenshots and bank setup free of identifying details.

On a phone and a desktop, play the film, enable English captions, pause and switch to 4K. The film should stay paused at the same moment. Resume and switch back to HD during playback. Close with Escape or the close button and check that sound stops. Reopen it and choose **Try a forecast** to reach the interactive June example.

Switch between Mac, iPhone and iPad on a narrow and a wide screen. Step through the pages, enlarge a screenshot, switch pages with the arrow keys and dismiss with Escape. Verify the sample transfer takes the June 21 low from −$510 to $0 and that resetting it restores the shortfall. The chart uses June balances from `Plan.demo.daily` and never reads a personal budget.

## Publishing to GitHub Pages

The [coming-soon site](https://budgetpuffin.com/) publishes only the contents of [site/public](../site/public). The GitHub link opens the app's source, while test packages, site tests and internal notes stay outside the site. Publishing the site does not create a version tag or release.

The [Website workflow](../.github/workflows/website.yml) runs the checks above on Linux for pull requests that change `site/public/`, `site/tests/`, the workflow, the page list in `app/Sources/App/Budget.swift`, `README.md`, `LICENSING.md` or the docs tree. Pull requests only validate the changes.

When a push to `main` changes `site/public/`, the workflow checks the merged files again and uploads just that directory to GitHub Pages. The deployment runs only after the checks pass. App-only and documentation-only changes leave the published site alone. To follow a deployment, open **Actions → Website**. If a check fails, fix the change in a pull request. For a temporary GitHub error, re-run the failed job on the latest website run for `main`.

In **Settings → Pages**, keep the publishing source set to **GitHub Actions**. In **Settings → Environments → github-pages**, allow deployments only from the `main` branch. The old `gh-pages` branch is no longer used.

The [custom domain](https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/managing-a-custom-domain-for-your-github-pages-site) is `budgetpuffin.com`. Keep [CNAME](../site/public/CNAME) in sync with GitHub Pages. Cloudflare serves four A records and four AAAA records for the root domain. The `www` CNAME points to `andrewkirc.github.io`. All nine records are DNS-only so GitHub Pages handles HTTPS and redirects. Keep the GitHub Pages domain configured while the DNS records point to GitHub.
