# Changelog

## [1.10.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.9.1...v1.10.0) (2026-12-29)


### Features

* **agents:** cc-reviewer, a step-based reviewer, with the comparison ([#460](https://github.com/mindcockpit-ai/cognitive-core/issues/460)) ([#462](https://github.com/mindcockpit-ai/cognitive-core/issues/462)) ([2ed1919](https://github.com/mindcockpit-ai/cognitive-core/commit/2ed191926ea5918667b6b53adafe0dfe4b534055))
* **install:** grounding skill delivered with the skills that require it ([#451](https://github.com/mindcockpit-ai/cognitive-core/issues/451)) ([d7b2913](https://github.com/mindcockpit-ai/cognitive-core/commit/d7b2913326b17784834c89b9d22e6bdbe6f0fce3))
* **skills:** delegate small read-only jobs to other local AI clients ([#459](https://github.com/mindcockpit-ai/cognitive-core/issues/459)) ([48be06a](https://github.com/mindcockpit-ai/cognitive-core/commit/48be06a92958a29a5933ae61415ad29b212e8739))


### Bug Fixes

* **install:** build-plugin.sh works on macOS and never leaves plugin/ half-built ([#455](https://github.com/mindcockpit-ai/cognitive-core/issues/455)) ([eaf9018](https://github.com/mindcockpit-ai/cognitive-core/commit/eaf9018a79dbb1d7bf24278cd00acf5d179bc2d4))
* **security:** a branch cannot switch the board guards off ([#476](https://github.com/mindcockpit-ai/cognitive-core/issues/476)) ([#478](https://github.com/mindcockpit-ai/cognitive-core/issues/478)) ([11f173b](https://github.com/mindcockpit-ai/cognitive-core/commit/11f173b5d5fb241a82d1ed77a23afba3ce389a09))
* **security:** board guards refuse when they cannot check, approvals ask a person ([#476](https://github.com/mindcockpit-ai/cognitive-core/issues/476)) ([#477](https://github.com/mindcockpit-ai/cognitive-core/issues/477)) ([fdbedba](https://github.com/mindcockpit-ai/cognitive-core/commit/fdbedba9e37f775b1f8bc064a487d3622879999e))
* **skills:** cc-review shows large files and compares its packages ([#474](https://github.com/mindcockpit-ai/cognitive-core/issues/474)) ([#475](https://github.com/mindcockpit-ai/cognitive-core/issues/475)) ([f26c200](https://github.com/mindcockpit-ai/cognitive-core/commit/f26c2004ab1025a1d6971457cbfc87aa12e2373c))
* **skills:** propose prompt linter runs on every platform and reports NOT RUN ([#445](https://github.com/mindcockpit-ai/cognitive-core/issues/445)) ([c4b859c](https://github.com/mindcockpit-ai/cognitive-core/commit/c4b859ce3642b5d23e2349b4b376964e869ace66))
* **skills:** sprint commands work on a user-owned project ([#472](https://github.com/mindcockpit-ai/cognitive-core/issues/472)) ([#473](https://github.com/mindcockpit-ai/cognitive-core/issues/473)) ([f680268](https://github.com/mindcockpit-ai/cognitive-core/commit/f6802688eb2c540848d062eec073b14c021bb9de))


### Tests

* **install:** update tests for every adapter in suite 38 ([#453](https://github.com/mindcockpit-ai/cognitive-core/issues/453)) ([b043b04](https://github.com/mindcockpit-ai/cognitive-core/commit/b043b04020ba2a89f6587fb20e203fa6642c3aa9))

## [1.9.1](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.9.0...v1.9.1) (2026-10-19)


### Bug Fixes

* **hooks:** _lib.sh works when sourced into zsh ([#430](https://github.com/mindcockpit-ai/cognitive-core/issues/430)) ([20928ab](https://github.com/mindcockpit-ai/cognitive-core/commit/20928aba38d2143a7fd56f6468d1d3b362a9b3dd))

## [1.9.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.8.1...v1.9.0) (2026-10-19)


### Features

* **cicd:** split self-hosted runner selection by trust level ([#428](https://github.com/mindcockpit-ai/cognitive-core/issues/428)) ([de99591](https://github.com/mindcockpit-ai/cognitive-core/commit/de9959188c5122586a31725e18a2285a1db35e4e))
* **skills:** pr-guard.sh evaluates PR lifecycle rules ([#419](https://github.com/mindcockpit-ai/cognitive-core/issues/419)) ([4915f5e](https://github.com/mindcockpit-ai/cognitive-core/commit/4915f5e770dd89c494ca7cce5cb7a1b4008f1e94))

## [1.8.1](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.8.0...v1.8.1) (2026-10-18)


### Bug Fixes

* **install:** escape config values used as sed replacements ([#237](https://github.com/mindcockpit-ai/cognitive-core/issues/237)) ([#392](https://github.com/mindcockpit-ai/cognitive-core/issues/392)) ([449ae2f](https://github.com/mindcockpit-ai/cognitive-core/commit/449ae2fadc7ef3dec69bf5a8b15f65c65a324910))
* **skills:** board status reports the status key; stale-ID hint on failed moves ([#414](https://github.com/mindcockpit-ai/cognitive-core/issues/414)) ([9f59127](https://github.com/mindcockpit-ai/cognitive-core/commit/9f59127446485d9afda74b17b70a8bec777fcc3e))
* **skills:** grep -c fallback leftovers; snapshot baselines ignore the version ([#411](https://github.com/mindcockpit-ai/cognitive-core/issues/411)) ([26f48bf](https://github.com/mindcockpit-ai/cognitive-core/commit/26f48bf877c51414080fa649ffab3c50edcc0fa2))
* **skills:** Jira ADF localIds are full UUIDs; ADF input passes through ([#417](https://github.com/mindcockpit-ai/cognitive-core/issues/417)) ([a89da27](https://github.com/mindcockpit-ai/cognitive-core/commit/a89da2782570b4a9e66f545cc75936bb6d5ce42e))

## [1.8.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.7.0...v1.8.0) (2026-10-13)


### Features

* **hooks:** Stop hook that blocks bare issue/PR references in replies ([#369](https://github.com/mindcockpit-ai/cognitive-core/issues/369)) ([d84a23f](https://github.com/mindcockpit-ai/cognitive-core/commit/d84a23ff17b6fcd39bc46ae30a4b97b200cb7393))


### Bug Fixes

* **adapters:** MCP server install ships source files only ([#399](https://github.com/mindcockpit-ai/cognitive-core/issues/399)) ([3aefcb3](https://github.com/mindcockpit-ai/cognitive-core/commit/3aefcb3c78b436198237dce7cc741d45077830b5))
* **cicd:** one approval gate for the project-board workflow ([#374](https://github.com/mindcockpit-ai/cognitive-core/issues/374)) ([bbdf887](https://github.com/mindcockpit-ai/cognitive-core/commit/bbdf887e3188e7a2c1608d82890bc71d1c31e395))
* **hooks:** grep -c count fallback and octal elapsed times at session start ([#408](https://github.com/mindcockpit-ai/cognitive-core/issues/408)) ([ba2a3b2](https://github.com/mindcockpit-ai/cognitive-core/commit/ba2a3b23d5ac16e2cc38595ea8ad5ad5e5e765c6))
* **hooks:** health-check exits silently at Hook Integrity on installed projects ([#352](https://github.com/mindcockpit-ai/cognitive-core/issues/352)) ([e0373c7](https://github.com/mindcockpit-ai/cognitive-core/commit/e0373c7df40a4a838b55378763e862d593c9a13e))
* **hooks:** qualified owner/repo#N links in validate-reply-links ([#394](https://github.com/mindcockpit-ai/cognitive-core/issues/394)) ([1899160](https://github.com/mindcockpit-ai/cognitive-core/commit/18991608332dfa2a0b65ee18eade1536d84b8398))
* **install:** update.sh adds files missing from installed skills ([#370](https://github.com/mindcockpit-ai/cognitive-core/issues/370)) ([57c0ce2](https://github.com/mindcockpit-ai/cognitive-core/commit/57c0ce2b999467ed39d03fad889ae6ccfdb95833))
* **skills:** harden project-board approve ([#383](https://github.com/mindcockpit-ai/cognitive-core/issues/383)) ([741cb9f](https://github.com/mindcockpit-ai/cognitive-core/commit/741cb9faef52a17965e5d1e36c743b236627d3a3))
* **skills:** project-board provider moves by status key and reports backend failures ([#377](https://github.com/mindcockpit-ai/cognitive-core/issues/377)) ([9aae9e4](https://github.com/mindcockpit-ai/cognitive-core/commit/9aae9e4911e7ba74f5bc8b12a8005f7fb3f25880))
* **skills:** project-board recipes use only provider calls ([#378](https://github.com/mindcockpit-ai/cognitive-core/issues/378)) ([2794ba8](https://github.com/mindcockpit-ai/cognitive-core/commit/2794ba88a0737b0f7502a1a58ca9176f69d6b71f))
* **skills:** project-board setup checks and repairs an existing board ([#380](https://github.com/mindcockpit-ai/cognitive-core/issues/380)) ([58b658e](https://github.com/mindcockpit-ai/cognitive-core/commit/58b658e7d8e652048558bd1fa69467e6a1fdec65))

## [1.7.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.6.1...v1.7.0) (2026-09-25)


### Features

* **hooks:** guard against credentials embedded in git remote URLs ([#319](https://github.com/mindcockpit-ai/cognitive-core/issues/319)) ([248f8a2](https://github.com/mindcockpit-ai/cognitive-core/commit/248f8a209a5861451afd966aa4561b61d228ef0d))
* **install:** local override marker and update.sh prune ([#328](https://github.com/mindcockpit-ai/cognitive-core/issues/328)) ([#333](https://github.com/mindcockpit-ai/cognitive-core/issues/333)) ([0d90d40](https://github.com/mindcockpit-ai/cognitive-core/commit/0d90d40b2ef413e3166fdaba7ce5e55d932a03b3))


### Bug Fixes

* **cicd:** bump create-pull-request to v8 (Node 24) ([#339](https://github.com/mindcockpit-ai/cognitive-core/issues/339)) ([5720229](https://github.com/mindcockpit-ai/cognitive-core/commit/5720229bf48ad690bc128c2de929fe55a4bcd7f2))
* **cicd:** validate the website token and repair the 1Password gate ([#337](https://github.com/mindcockpit-ai/cognitive-core/issues/337)) ([8cae296](https://github.com/mindcockpit-ai/cognitive-core/commit/8cae296235baa78630013643e0ab1e43eb08eed9))
* **hooks:** harden the git remote credential guard ([#341](https://github.com/mindcockpit-ai/cognitive-core/issues/341)) ([a332b69](https://github.com/mindcockpit-ai/cognitive-core/commit/a332b69d044ba385616b2d3692d59fcabdcd2212))


### Tests

* **hooks:** scope suite 17 orphan auto-kill to its own processes ([#343](https://github.com/mindcockpit-ai/cognitive-core/issues/343)) ([e8a2c49](https://github.com/mindcockpit-ai/cognitive-core/commit/e8a2c492754647fc59dbbb22e2ff097a6364aef5))
* **hooks:** stop suite 17 leaking sleep processes ([#342](https://github.com/mindcockpit-ai/cognitive-core/issues/342)) ([cbeaba0](https://github.com/mindcockpit-ai/cognitive-core/commit/cbeaba0d572c8fc3aa6241b8fd92b5cccc2a02a0))

## [1.6.1](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.6.0...v1.6.1) (2026-09-25)


### Bug Fixes

* **hooks:** default EXCLUDE .claude/ + strip AI-tell chars from framework code ([#316](https://github.com/mindcockpit-ai/cognitive-core/issues/316)) ([#317](https://github.com/mindcockpit-ai/cognitive-core/issues/317)) ([4dbd20f](https://github.com/mindcockpit-ai/cognitive-core/commit/4dbd20fe89213feea49492d1dec1b1d1d19447ef))
* **hooks:** exclude the merge-* subcommands from the shared-state gate ([#322](https://github.com/mindcockpit-ai/cognitive-core/issues/322)) ([4cc925e](https://github.com/mindcockpit-ai/cognitive-core/commit/4cc925e111974529309e607719246248b4631c61))

## [1.6.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.5.0...v1.6.0) (2026-06-06)


### Features

* **cicd:** add pnpm detection, language gating, development branch ([#254](https://github.com/mindcockpit-ai/cognitive-core/issues/254)) ([234af7b](https://github.com/mindcockpit-ai/cognitive-core/commit/234af7bf4723bdb840efd8cd4571c7d8bfd1ef87))
* **hooks:** add check-forbidden-chars.sh for AI-tell character enforcement ([#291](https://github.com/mindcockpit-ai/cognitive-core/issues/291)) ([382063a](https://github.com/mindcockpit-ai/cognitive-core/commit/382063a11b0c246951bdff7c271b9a4112b12218))
* **hooks:** EXCLUDE path-prefix directive for check-forbidden-chars (re-land) ([#308](https://github.com/mindcockpit-ai/cognitive-core/issues/308)) ([9974508](https://github.com/mindcockpit-ai/cognitive-core/commit/9974508624c318e72d11fbf5b7c208c8f6470c38))
* **install:** CC_FRAMEWORK_ROOT anchor + TOFU migration + conf hardening ([#260](https://github.com/mindcockpit-ai/cognitive-core/issues/260)) ([#261](https://github.com/mindcockpit-ai/cognitive-core/issues/261)) ([933bef5](https://github.com/mindcockpit-ai/cognitive-core/commit/933bef544cd8d6bf336da225bb89e4e00cdbe8e4))


### Bug Fixes

* **cicd:** board-automation handles PRs with no linked issues ([#302](https://github.com/mindcockpit-ai/cognitive-core/issues/302)) ([d480ee8](https://github.com/mindcockpit-ai/cognitive-core/commit/d480ee82c33ca7bd338e227dd5a7b97cbd33ded9))
* **cicd:** closure-guard routes reopened issue to To Be Tested ([#262](https://github.com/mindcockpit-ai/cognitive-core/issues/262)) ([#264](https://github.com/mindcockpit-ai/cognitive-core/issues/264)) ([3743c41](https://github.com/mindcockpit-ai/cognitive-core/commit/3743c41098389a4a3e7e3da1b687ff0e0380cb19))
* **cicd:** guard closure-guard grep pattern with -- ([#262](https://github.com/mindcockpit-ai/cognitive-core/issues/262)) ([#263](https://github.com/mindcockpit-ai/cognitive-core/issues/263)) ([15e8695](https://github.com/mindcockpit-ai/cognitive-core/commit/15e86956d6365355fea345b0306f0a774f4e2816))
* **cicd:** harden project-board automation against silent gh failures ([#285](https://github.com/mindcockpit-ai/cognitive-core/issues/285)) ([#286](https://github.com/mindcockpit-ai/cognitive-core/issues/286)) ([cbf36d1](https://github.com/mindcockpit-ai/cognitive-core/commit/cbf36d1961888b96832d01341a01e6443ce398e8))
* **cicd:** pr-merged respects approval gate, stops In-Progress bounce ([#312](https://github.com/mindcockpit-ai/cognitive-core/issues/312)) ([#313](https://github.com/mindcockpit-ai/cognitive-core/issues/313)) ([c434b67](https://github.com/mindcockpit-ai/cognitive-core/commit/c434b67eaa440d276eb005876e5b466b6bfa3180))
* **cicd:** replace per-issue REST loop in board-reconcile with bulk GraphQL ([#287](https://github.com/mindcockpit-ai/cognitive-core/issues/287)) ([#288](https://github.com/mindcockpit-ai/cognitive-core/issues/288)) ([c6f5943](https://github.com/mindcockpit-ai/cognitive-core/commit/c6f5943b8883ea94865e5d1da3e0ea25bac6760b))
* **hooks:** forbidden-chars portability + relocation + tests ([#293](https://github.com/mindcockpit-ai/cognitive-core/issues/293) [#294](https://github.com/mindcockpit-ai/cognitive-core/issues/294) [#295](https://github.com/mindcockpit-ai/cognitive-core/issues/295)) ([#298](https://github.com/mindcockpit-ai/cognitive-core/issues/298)) ([157565a](https://github.com/mindcockpit-ai/cognitive-core/commit/157565aca6804743da8dea1af0d4c545801a4129))
* **hooks:** make check-forbidden-chars.sh pure ASCII; clarify docs ([#306](https://github.com/mindcockpit-ai/cognitive-core/issues/306)) ([7077e90](https://github.com/mindcockpit-ai/cognitive-core/commit/7077e90444281ede01f2361c2ec16c92f745d1c0))
* **hooks:** scan markdown for secrets, require BEGIN+END for PEM ([#305](https://github.com/mindcockpit-ai/cognitive-core/issues/305)) ([2605385](https://github.com/mindcockpit-ai/cognitive-core/commit/26053853d505914cf0bf48b03dbeabd9dfa38bb6))
* **hooks:** validate-bash branch/merge guards respect leading "cd &lt;path&gt;" ([#283](https://github.com/mindcockpit-ai/cognitive-core/issues/283)) ([#284](https://github.com/mindcockpit-ai/cognitive-core/issues/284)) ([f3aac78](https://github.com/mindcockpit-ai/cognitive-core/commit/f3aac78e1087057db1e3d452287002e02cf2cdfb))
* **hooks:** WebFetch 'don't ask again' never persists — repair session cache key ([#310](https://github.com/mindcockpit-ai/cognitive-core/issues/310)) ([#311](https://github.com/mindcockpit-ai/cognitive-core/issues/311)) ([89be9c3](https://github.com/mindcockpit-ai/cognitive-core/commit/89be9c30edaa90d9d7f5312d2df661a6c78c78e7))
* **install:** anchor state-dir matchers + add lint guard ([#265](https://github.com/mindcockpit-ai/cognitive-core/issues/265)) ([#276](https://github.com/mindcockpit-ai/cognitive-core/issues/276)) ([e3c118d](https://github.com/mindcockpit-ai/cognitive-core/commit/e3c118d4b5d1241959acb8a5f947a05386877af8))
* **install:** escape $1 in generated conf to prevent unbound variable ([#249](https://github.com/mindcockpit-ai/cognitive-core/issues/249)) ([39a4024](https://github.com/mindcockpit-ai/cognitive-core/commit/39a40248f9b49b4dd0a7e1e9b3b17ac695a0279c))
* **install:** register post-fetch-cache hook + add patch utility ([#309](https://github.com/mindcockpit-ai/cognitive-core/issues/309)) ([452b850](https://github.com/mindcockpit-ai/cognitive-core/commit/452b850967a47049ecdaebde22ef478f6f4d8b59))
* **security:** validate $SOURCE at every consumer ([#256](https://github.com/mindcockpit-ai/cognitive-core/issues/256)) ([#282](https://github.com/mindcockpit-ai/cognitive-core/issues/282)) ([0d943ea](https://github.com/mindcockpit-ai/cognitive-core/commit/0d943ea8129a326591ac18046e33b473cbb9a5d6))
* **skills, cicd:** skill-sync preamble parsing + project-board workflow guards ([#259](https://github.com/mindcockpit-ai/cognitive-core/issues/259)) ([01cd92f](https://github.com/mindcockpit-ai/cognitive-core/commit/01cd92f95d681aed0d3a69fa7c79c39d693ee66f)), closes [#255](https://github.com/mindcockpit-ai/cognitive-core/issues/255)
* **skills:** approve flow adds 'approved' label before closing ([#314](https://github.com/mindcockpit-ai/cognitive-core/issues/314)) ([#315](https://github.com/mindcockpit-ai/cognitive-core/issues/315)) ([1254c70](https://github.com/mindcockpit-ai/cognitive-core/commit/1254c7083a3564006dffd6411c880503c739bdaa))
* **tests:** scope suite 25 lint + add real assertions ([#278](https://github.com/mindcockpit-ai/cognitive-core/issues/278)) ([#279](https://github.com/mindcockpit-ai/cognitive-core/issues/279)) ([bdd2d59](https://github.com/mindcockpit-ai/cognitive-core/commit/bdd2d5906c711175ac4874a598d9f4fd57854ffe))
* **tests:** SIGPIPE race, macOS portability, stale suite 16 ([#252](https://github.com/mindcockpit-ai/cognitive-core/issues/252)) ([f2c3962](https://github.com/mindcockpit-ai/cognitive-core/commit/f2c39624b0c806128751deafbc61f6f6b3973674))


### Code Refactoring

* **hooks:** set -e alignment + Perl trust-boundary doc (closes [#297](https://github.com/mindcockpit-ai/cognitive-core/issues/297)) ([#300](https://github.com/mindcockpit-ai/cognitive-core/issues/300)) ([429b81e](https://github.com/mindcockpit-ai/cognitive-core/commit/429b81e95fa70a638053bfe37047c34c2135de75))


### Tests

* **hooks:** unit-test check-forbidden-chars.sh (31 cases) ([#292](https://github.com/mindcockpit-ai/cognitive-core/issues/292)) ([8e1d9ca](https://github.com/mindcockpit-ai/cognitive-core/commit/8e1d9caaa20ec1e1afab274c0021388dcad3283f))

## [Unreleased]

### Added

- `core/git-hooks/check-forbidden-chars.sh` — opt-in pre-commit hook that blocks AI-tell characters (em-dash, smart quotes, zero-width spaces, etc.) in staged files. Two enforcement modes: ASCII-only for source code, configurable blocklist for docs. Not auto-installed by `update.sh` — see [`core/skills/pre-commit/SKILL.md`](core/skills/pre-commit/SKILL.md) for opt-in instructions. ([#291](https://github.com/mindcockpit-ai/cognitive-core/pull/291))

- `core/git-hooks/check-forbidden-chars.sh`: optional `EXCLUDE` config directive — space-separated path prefixes to skip (e.g. vendored/framework directories that legitimately contain AI-tell characters in comments).

### Changed

- project-board: an issue is closed only when its status and content could be read ([#476](https://github.com/mindcockpit-ai/cognitive-core/issues/476)). What existing installations notice:
  - Jira and YouTrack without a status map: the approval check now also applies to the default test columns ("In Review", "To Verify"). Projects with other column names set `CC_JIRA_STATUS_MAP` or `CC_YOUTRACK_STATUS_MAP`
  - Jira: open task items in the description block a close
  - Jira and YouTrack: a cancellation ends in Canceled, no longer in Done. The project needs such a status, and on Jira a transition to it; another name is set with `canceled=` in the status map
  - When the board cannot be read, closing stops with exit 2. `issue close --force` still closes: it skips every check and is written to the security log
  - With the approval gate on, only `board approve` sets the `approved` label
  - The hook asks before `issue close --force`, `board move <N> done`, a new issue with the `approved` label, and a direct close with a cancellation comment
- A branch can no longer switch off `CC_REQUIRE_HUMAN_APPROVAL` or `CC_REQUIRE_CLOSURE_VERIFICATION` ([#476](https://github.com/mindcockpit-ai/cognitive-core/issues/476)). What existing installations notice:
  - Switching off counts after the merge into the default branch and a `git fetch`; switching on counts at once. A conf that neither git nor the default branch knows still decides alone
  - When the default branch is unknown (for example `trunk` without `origin/HEAD`), both stay on: run `git remote set-head origin -a`
  - Only `false` switches off. Other spellings (`no`, `False`) and environment variables did so before and no longer do: write `false` into the conf instead
  - On the default branch the value has to be one plain line; a value built from a variable or inside a condition keeps the protection on
  - With only the closure check off, the questions before an approval stay
  - A conf that ends while it is loaded no longer ends the hook without an answer: it asks
  - `provider gate` shows the settings that count

### Fixed

- `core/git-hooks/check-forbidden-chars.sh` is now pure ASCII — a stray `§` in a comment would have failed the hook's own ASCII-only check when committed under a project that lints `.sh` in ASCII mode.

### Documentation

- `core/skills/pre-commit/SKILL.md`: document the inline-locale-strings case (put such extensions in `DOC_EXT`/blocklist so accented letters are allowed) and clarify that a single commit is bypassed with `git commit --no-verify` (distinct from the lint hook's `SKIP_LINT`).

## [1.5.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.4.1...v1.5.0) (2026-04-14)


### Features

* **hooks:** angular guard — deprecation animations provider, Tailwind host conflict ([31177c2](https://github.com/mindcockpit-ai/cognitive-core/commit/31177c2b85a659e88811ea98749aca8a27d6d30d))
* **hooks:** detect orphaned tool subprocesses after session crash ([#154](https://github.com/mindcockpit-ai/cognitive-core/issues/154)) ([#242](https://github.com/mindcockpit-ai/cognitive-core/issues/242)) ([77161e1](https://github.com/mindcockpit-ai/cognitive-core/commit/77161e1bf51e71ab735de2307e3a8c223078b3a8))
* **hooks:** shared-state guard — block push/merge/Jira without approval ([#228](https://github.com/mindcockpit-ai/cognitive-core/issues/228)) ([591a643](https://github.com/mindcockpit-ai/cognitive-core/commit/591a64337b25fda0c7b473a559b6bbe13637fa30))
* **install:** add .gitattributes template for UTF-8 + LF enforcement ([#216](https://github.com/mindcockpit-ai/cognitive-core/issues/216)) ([#224](https://github.com/mindcockpit-ai/cognitive-core/issues/224)) ([3fdaf53](https://github.com/mindcockpit-ai/cognitive-core/commit/3fdaf53d8cad7182f6657eafd757a008ed57e06d))
* **install:** auto-branch for cognitive-core updates ([#199](https://github.com/mindcockpit-ai/cognitive-core/issues/199)) ([#225](https://github.com/mindcockpit-ai/cognitive-core/issues/225)) ([f3782d8](https://github.com/mindcockpit-ai/cognitive-core/commit/f3782d8f5aaa784d9a7871be4ff908c5c6c78115))
* **packs:** add NestJS/ORM/hexagonal/error-handling rules to node pack ([#240](https://github.com/mindcockpit-ai/cognitive-core/issues/240)) ([#243](https://github.com/mindcockpit-ai/cognitive-core/issues/243)) ([a50e424](https://github.com/mindcockpit-ai/cognitive-core/commit/a50e4240c0cd4617d5b43dbeb41de55b12a32ab4))
* **rules:** add Angular 21 conventions rule with security enforcement ([#213](https://github.com/mindcockpit-ai/cognitive-core/issues/213)) ([#214](https://github.com/mindcockpit-ai/cognitive-core/issues/214)) ([c5b7247](https://github.com/mindcockpit-ai/cognitive-core/commit/c5b724792c8ae0d491460b4dfd2c4621d18c78af))
* **rules:** add Spring Boot conventions rule with security enforcement ([#177](https://github.com/mindcockpit-ai/cognitive-core/issues/177)) ([e4a7f94](https://github.com/mindcockpit-ai/cognitive-core/commit/e4a7f948d1044109f11b41cde34f71268c4a9055))
* **skills:** add CTF quick-scan reconnaissance script ([935bfca](https://github.com/mindcockpit-ai/cognitive-core/commit/935bfcad6fc24ecd4acb9319ec6b578f06669615))
* **skills:** add project-board provider layer — GitHub, Jira, YouTrack ([006962c](https://github.com/mindcockpit-ai/cognitive-core/commit/006962cc8488598434d8ff44e768272113685ff5))
* **skills:** netsavehtml patterns — SSRF, iframe srcdoc, Security 7 ([#227](https://github.com/mindcockpit-ai/cognitive-core/issues/227)) ([c0ba22e](https://github.com/mindcockpit-ai/cognitive-core/commit/c0ba22ed82842077486a546c99672582734b8188))


### Bug Fixes

* **adapters:** address deferred review findings — f-strings, callable, load_config DRY ([#139](https://github.com/mindcockpit-ai/cognitive-core/issues/139)) ([9f5c45f](https://github.com/mindcockpit-ai/cognitive-core/commit/9f5c45f02cfafb8c129e152862f6cfd4545eb9e6))
* **adapters:** address P3 peer review — shlex.quote, dead imports, __init__.py ([#139](https://github.com/mindcockpit-ai/cognitive-core/issues/139)) ([324de35](https://github.com/mindcockpit-ai/cognitive-core/commit/324de35ca26556d66e360deac4573f4ce7b0371b))
* **cicd:** add daily board reconciliation + harden jq parsing ([9dc1e00](https://github.com/mindcockpit-ai/cognitive-core/commit/9dc1e004061887a0e626dc7bc8af7c4be2a02116))
* **cicd:** replace last-comment check with label-based approval signal ([#188](https://github.com/mindcockpit-ai/cognitive-core/issues/188)) ([77f88d5](https://github.com/mindcockpit-ai/cognitive-core/commit/77f88d5cd64d30d5028a91916a234cf8d991c7f4))
* **hooks:** add 14 missing Spring Boot patterns to version guard ([#174](https://github.com/mindcockpit-ai/cognitive-core/issues/174)) ([c6818c6](https://github.com/mindcockpit-ai/cognitive-core/commit/c6818c658508367c048a96e8d3a751de64b1716c))
* **hooks:** allow safe Jira transitions via CC_JIRA_ALLOWED_TRANSITIONS ([#233](https://github.com/mindcockpit-ai/cognitive-core/issues/233)) ([e260c99](https://github.com/mindcockpit-ai/cognitive-core/commit/e260c999863d31961d1fe31ec92a973dc4c510b9))
* **hooks:** harden core hooks and wire session lifecycle ([#241](https://github.com/mindcockpit-ai/cognitive-core/issues/241)) ([264f589](https://github.com/mindcockpit-ai/cognitive-core/commit/264f589af04bea3b757c690568f50b92367987dd))
* **hooks:** require approved label for closure guard exemption ([#188](https://github.com/mindcockpit-ai/cognitive-core/issues/188)) ([0bd558c](https://github.com/mindcockpit-ai/cognitive-core/commit/0bd558c1df210b3bbd9adb89ee9cced176e26ed8))
* **hooks:** revive dead @MockBean guard ([#172](https://github.com/mindcockpit-ai/cognitive-core/issues/172)) ([#221](https://github.com/mindcockpit-ai/cognitive-core/issues/221)) ([db5becf](https://github.com/mindcockpit-ai/cognitive-core/commit/db5becfadc9379f34e49b83a5c6dc920d61e971c))
* **hooks:** secure version cache — project-local with mtime invalidation ([#176](https://github.com/mindcockpit-ai/cognitive-core/issues/176)) ([#223](https://github.com/mindcockpit-ai/cognitive-core/issues/223)) ([c054125](https://github.com/mindcockpit-ai/cognitive-core/commit/c0541258adda8c368e466b58e2228955148fe3e8))
* **hooks:** tiered enforcement — deny for security, ask for deprecated ([#171](https://github.com/mindcockpit-ai/cognitive-core/issues/171)) ([#222](https://github.com/mindcockpit-ai/cognitive-core/issues/222)) ([0e6aa18](https://github.com/mindcockpit-ai/cognitive-core/commit/0e6aa18af5f8a79f7e5c7ebaac81f0aec7cbfc97))
* **project-board:** address v1.5.0 peer review findings ([2d1dddd](https://github.com/mindcockpit-ai/cognitive-core/commit/2d1dddd53aa2ce326b0a9ed1691abf6030c1a9e5))
* **security:** add gh api state-change detection to validate-bash hook ([#189](https://github.com/mindcockpit-ai/cognitive-core/issues/189)) ([4c33746](https://github.com/mindcockpit-ai/cognitive-core/commit/4c33746de518a79d197a145d564a3b3eef9bba44))


### Code Refactoring

* **adapters:** extract shared defaults to _adapter-lib.sh — Phase P2 ([#139](https://github.com/mindcockpit-ai/cognitive-core/issues/139)) ([f70c953](https://github.com/mindcockpit-ai/cognitive-core/commit/f70c9539cad75af678429c4bee6990b47fb6f3ff))
* **adapters:** extract shared Python utilities to generate_utils.py — Phase P3 ([#139](https://github.com/mindcockpit-ai/cognitive-core/issues/139)) ([80dfa6e](https://github.com/mindcockpit-ai/cognitive-core/commit/80dfa6e50f1e53e1ddc91b3e66772fd90b78ceb6))
* eliminate DRY/KISS violations — shared libraries ([#139](https://github.com/mindcockpit-ai/cognitive-core/issues/139)) ([#220](https://github.com/mindcockpit-ai/cognitive-core/issues/220)) ([007f717](https://github.com/mindcockpit-ai/cognitive-core/commit/007f717e0f431a0d5468cd63b7ba56ba8aea41e6))
* **packs:** extract fitness check framework to _common.sh - Phase P4 ([#139](https://github.com/mindcockpit-ai/cognitive-core/issues/139)) ([dc1073b](https://github.com/mindcockpit-ai/cognitive-core/commit/dc1073b91232a629693855d2543360e3e44564ec))
* **tests:** extract shared adapter test helpers — Phase P5 ([#139](https://github.com/mindcockpit-ai/cognitive-core/issues/139)) ([7a5407c](https://github.com/mindcockpit-ai/cognitive-core/commit/7a5407c28846ad98857b3ec34ef188696c65ac72))

## [1.4.1](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.4.0...v1.4.1) (2026-04-01)


### Bug Fixes

* **install:** read version from version.txt instead of parsing install.sh ([d51854b](https://github.com/mindcockpit-ai/cognitive-core/commit/d51854b2ef68a1f38abf09133ffc03f956f9bf3e))

## [1.4.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.3.0...v1.4.0) (2026-04-01)


### Features

* **adapters:** add VS Code adapter — Copilot, Continue.dev, Cline ([#81](https://github.com/mindcockpit-ai/cognitive-core/issues/81)) ([b8710db](https://github.com/mindcockpit-ai/cognitive-core/commit/b8710db60641ce2fde9b7429fc73dd189862f343))
* add _cc_rg() ripgrep wrapper with grep fallback ([#134](https://github.com/mindcockpit-ai/cognitive-core/issues/134)) ([bce9056](https://github.com/mindcockpit-ai/cognitive-core/commit/bce905668baa2489bcc0af6fd248c772614912f0))
* **hooks:** add inter-session coordination guard ([#144](https://github.com/mindcockpit-ai/cognitive-core/issues/144)) ([20c8fe6](https://github.com/mindcockpit-ai/cognitive-core/commit/20c8fe6c80655e2e971e5b12624f5622eb4e15cc))
* **hooks:** add session-scoped domain cache for fetch hook ([60670e0](https://github.com/mindcockpit-ai/cognitive-core/commit/60670e080549628c63aa6b4f15e7aad53296a4d9))
* **hooks:** inter-session coordination guard ([#144](https://github.com/mindcockpit-ai/cognitive-core/issues/144)) ([e6a6786](https://github.com/mindcockpit-ai/cognitive-core/commit/e6a6786cf40af6614b57ebae6bb10bda13983ed9))
* **hooks:** notification system for agent completion events ([#158](https://github.com/mindcockpit-ai/cognitive-core/issues/158)) ([5c6342a](https://github.com/mindcockpit-ai/cognitive-core/commit/5c6342af77a749ae28866311f0c4cad3e35cec93))
* **hooks:** register post-fetch-cache in settings template and installer ([9d40e62](https://github.com/mindcockpit-ai/cognitive-core/commit/9d40e629c853d76880d502597d83816a7d611b39))
* **skills:** add codebase grounding to validate-prompt.sh (Layer 2) ([#184](https://github.com/mindcockpit-ai/cognitive-core/issues/184)) ([d5f16d0](https://github.com/mindcockpit-ai/cognitive-core/commit/d5f16d0f416143d040cfe4de9906fe14ed12893a)), closes [#169](https://github.com/mindcockpit-ai/cognitive-core/issues/169)
* **skills:** add validate-prompt.sh — deterministic prompt linter ([#181](https://github.com/mindcockpit-ai/cognitive-core/issues/181)) ([3178c3f](https://github.com/mindcockpit-ai/cognitive-core/commit/3178c3f9fd0c28ae65a0a82115670152e837970d)), closes [#163](https://github.com/mindcockpit-ai/cognitive-core/issues/163)
* **skills:** project-board propose — smart implementation prompt generator ([#140](https://github.com/mindcockpit-ai/cognitive-core/issues/140)) ([87b925d](https://github.com/mindcockpit-ai/cognitive-core/commit/87b925db5bfe8e0d37c2b6cfb681e9c724990b51))
* **skills:** project-board propose — smart implementation prompt generator ([#140](https://github.com/mindcockpit-ai/cognitive-core/issues/140)) ([1084485](https://github.com/mindcockpit-ai/cognitive-core/commit/1084485962fc48f787e4476dea61a2694a488690))
* **smoke-test:** ability-type decomposition — reference implementation for [#195](https://github.com/mindcockpit-ai/cognitive-core/issues/195) ([#197](https://github.com/mindcockpit-ai/cognitive-core/issues/197)) ([50fb9c3](https://github.com/mindcockpit-ai/cognitive-core/commit/50fb9c34c0b69576fff95eb20fd4ae901a81749e))


### Bug Fixes

* **adapters:** remove duplicate skill registration in Claude adapter ([f275832](https://github.com/mindcockpit-ai/cognitive-core/commit/f2758323628b89edf6fb26060b324898c89891f7))
* **adapters:** remove duplicate skill registration in Claude adapter ([9577a2e](https://github.com/mindcockpit-ai/cognitive-core/commit/9577a2ec5758e8c3d8d858bdad3e09d0680a1e7c)), closes [#147](https://github.com/mindcockpit-ai/cognitive-core/issues/147)
* **adapters:** resolve merge conflict with main ([ccd141d](https://github.com/mindcockpit-ai/cognitive-core/commit/ccd141d2b6b1bee3d7fbafac4b854ab47fe8cf23))
* **cicd:** migrate board automation to GitHub App token ([#180](https://github.com/mindcockpit-ai/cognitive-core/issues/180)) ([8c42dd4](https://github.com/mindcockpit-ai/cognitive-core/commit/8c42dd48b6d71505e94e2e070e93fee29c875fe7))
* **cicd:** replace heredoc with string concat in closure guard comment ([35b6a21](https://github.com/mindcockpit-ai/cognitive-core/commit/35b6a211f4ae722e0dd238f830aa87000d49d872))
* **ci:** resolve security hook test failures and board automation errors ([1b25b53](https://github.com/mindcockpit-ai/cognitive-core/commit/1b25b531ea787f750811662edb34caca424cfd33))
* **claude-adapter:** create .claude/commands/ stubs for user-invocable skills ([b8952f5](https://github.com/mindcockpit-ai/cognitive-core/commit/b8952f55b6403548496728313cba27bfbee7fb3d)), closes [#146](https://github.com/mindcockpit-ai/cognitive-core/issues/146)
* **claude-adapter:** create .claude/commands/ stubs for user-invocable skills ([36b8a22](https://github.com/mindcockpit-ai/cognitive-core/commit/36b8a22b10807082bd9741fa673792146625df6f)), closes [#146](https://github.com/mindcockpit-ai/cognitive-core/issues/146)
* **hooks:** harden notify-complete against regex injection + ANSI injection ([#193](https://github.com/mindcockpit-ai/cognitive-core/issues/193)) ([7b61a0a](https://github.com/mindcockpit-ai/cognitive-core/commit/7b61a0a9a45b8fbdd04a62aa9422dc89e4731cc4))
* **install:** add security + AI tooling patterns to gitignore template ([#194](https://github.com/mindcockpit-ai/cognitive-core/issues/194)) ([411f78d](https://github.com/mindcockpit-ai/cognitive-core/commit/411f78d798905f7d99f6de522a20538e15474ab0))
* **install:** add session-started, MCP server, gitignore to template ([#185](https://github.com/mindcockpit-ai/cognitive-core/issues/185)) ([67ae1e0](https://github.com/mindcockpit-ai/cognitive-core/commit/67ae1e047578ff0bbef3ea73c7b2d5aa49414969))
* **install:** clean orphaned command stubs during update ([#147](https://github.com/mindcockpit-ai/cognitive-core/issues/147)) ([2035cd2](https://github.com/mindcockpit-ai/cognitive-core/commit/2035cd24dd071b9cb94d23e665f2243007d7f8d6))
* **jira:** convert markdown to proper ADF in issue create and comment ([2364d76](https://github.com/mindcockpit-ai/cognitive-core/commit/2364d765b300ba6544557f56599bd1dacc8d07d3)), closes [#145](https://github.com/mindcockpit-ai/cognitive-core/issues/145)
* **jira:** migrate to /rest/api/3/search/jql endpoint ([#160](https://github.com/mindcockpit-ai/cognitive-core/issues/160)) ([29b5f5a](https://github.com/mindcockpit-ai/cognitive-core/commit/29b5f5a5796c14ad106991e4a057b2e3bd517663)), closes [#150](https://github.com/mindcockpit-ai/cognitive-core/issues/150)
* **jira:** wiki markup to ADF, status map lookups, hook hardening ([#198](https://github.com/mindcockpit-ai/cognitive-core/issues/198), [#206](https://github.com/mindcockpit-ai/cognitive-core/issues/206)) ([#211](https://github.com/mindcockpit-ai/cognitive-core/issues/211)) ([75ab524](https://github.com/mindcockpit-ai/cognitive-core/commit/75ab5245bf0979c957adb5d88483472a52ad1953))
* **plugin,docs:** sync missing hooks + agent health docs ([#164](https://github.com/mindcockpit-ai/cognitive-core/issues/164), [#165](https://github.com/mindcockpit-ai/cognitive-core/issues/165)) ([#179](https://github.com/mindcockpit-ai/cognitive-core/issues/179)) ([26167be](https://github.com/mindcockpit-ai/cognitive-core/commit/26167be05ea301e3f1f63892967888f8abf58f30))
* **security:** closure guard review fixes — uppercase X, audit log, test gaps ([#182](https://github.com/mindcockpit-ai/cognitive-core/issues/182)) ([#186](https://github.com/mindcockpit-ai/cognitive-core/issues/186)) ([5f23cc0](https://github.com/mindcockpit-ai/cognitive-core/commit/5f23cc0ed459e1e3265bf2922476f82ef4cb11a8))
* **security:** deterministic closure guard for pb_issue_close ([#182](https://github.com/mindcockpit-ai/cognitive-core/issues/182)) ([#183](https://github.com/mindcockpit-ai/cognitive-core/issues/183)) ([ea31144](https://github.com/mindcockpit-ai/cognitive-core/commit/ea311444db6af62b79e2a5d8b3ee6e8db01ea015))
* **skills:** provider browse URLs + security hardening ([#161](https://github.com/mindcockpit-ai/cognitive-core/issues/161)) ([#166](https://github.com/mindcockpit-ai/cognitive-core/issues/166)) ([b950559](https://github.com/mindcockpit-ai/cognitive-core/commit/b950559cb403cc9196dc209645c861c573f5bb1d))
* **skills:** resolve code review findings — POSIX regex, provider consistency ([08b2cde](https://github.com/mindcockpit-ai/cognitive-core/commit/08b2cdeee16cb26ff9cd60b18c11bb615571ffe2))
* **skills:** resolve propose verification gaps — recipe ref, provider support, business mode ([764f6cd](https://github.com/mindcockpit-ai/cognitive-core/commit/764f6cdbe2ff59add288def4e5c7b7794ed4fb17))
* **tests:** clean Section 32 grep pipeline ([#182](https://github.com/mindcockpit-ai/cognitive-core/issues/182)) ([#191](https://github.com/mindcockpit-ai/cognitive-core/issues/191)) ([d5a83f5](https://github.com/mindcockpit-ai/cognitive-core/commit/d5a83f5094df8514ec5bcc5a1bc4dedd05d29e60))
* **tests:** replace vacuous ADF assertion with real exit-code check ([#182](https://github.com/mindcockpit-ai/cognitive-core/issues/182)) ([#190](https://github.com/mindcockpit-ai/cognitive-core/issues/190)) ([35ced3f](https://github.com/mindcockpit-ai/cognitive-core/commit/35ced3f71430cac05851d7067662379bf882fc33))

## [1.3.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.2.0...v1.3.0) (2026-03-28)


### Features

* **adapters:** add VS Code adapter — Copilot, Continue.dev, Cline ([#81](https://github.com/mindcockpit-ai/cognitive-core/issues/81)) ([b8710db](https://github.com/mindcockpit-ai/cognitive-core/commit/b8710db60641ce2fde9b7429fc73dd189862f343))
* add _cc_rg() ripgrep wrapper with grep fallback ([#134](https://github.com/mindcockpit-ai/cognitive-core/issues/134)) ([bce9056](https://github.com/mindcockpit-ai/cognitive-core/commit/bce905668baa2489bcc0af6fd248c772614912f0))
* **agents:** background agent timeout and health monitoring ([#74](https://github.com/mindcockpit-ai/cognitive-core/issues/74)) ([db33cce](https://github.com/mindcockpit-ai/cognitive-core/commit/db33cce13c741053e4f02d62e6f51d51795d3ad2))
* **hooks:** add inter-session coordination guard ([#144](https://github.com/mindcockpit-ai/cognitive-core/issues/144)) ([20c8fe6](https://github.com/mindcockpit-ai/cognitive-core/commit/20c8fe6c80655e2e971e5b12624f5622eb4e15cc))
* **hooks:** add session-scoped domain cache for fetch hook ([60670e0](https://github.com/mindcockpit-ai/cognitive-core/commit/60670e080549628c63aa6b4f15e7aad53296a4d9))
* **hooks:** inter-session coordination guard ([#144](https://github.com/mindcockpit-ai/cognitive-core/issues/144)) ([e6a6786](https://github.com/mindcockpit-ai/cognitive-core/commit/e6a6786cf40af6614b57ebae6bb10bda13983ed9))
* **hooks:** notification system for agent completion events ([#158](https://github.com/mindcockpit-ai/cognitive-core/issues/158)) ([5c6342a](https://github.com/mindcockpit-ai/cognitive-core/commit/5c6342af77a749ae28866311f0c4cad3e35cec93))
* **hooks:** register post-fetch-cache in settings template and installer ([9d40e62](https://github.com/mindcockpit-ai/cognitive-core/commit/9d40e629c853d76880d502597d83816a7d611b39))
* **skills:** add codebase grounding to validate-prompt.sh (Layer 2) ([#184](https://github.com/mindcockpit-ai/cognitive-core/issues/184)) ([d5f16d0](https://github.com/mindcockpit-ai/cognitive-core/commit/d5f16d0f416143d040cfe4de9906fe14ed12893a)), closes [#169](https://github.com/mindcockpit-ai/cognitive-core/issues/169)
* **skills:** add validate-prompt.sh — deterministic prompt linter ([#181](https://github.com/mindcockpit-ai/cognitive-core/issues/181)) ([3178c3f](https://github.com/mindcockpit-ai/cognitive-core/commit/3178c3f9fd0c28ae65a0a82115670152e837970d)), closes [#163](https://github.com/mindcockpit-ai/cognitive-core/issues/163)
* **skills:** project-board propose — smart implementation prompt generator ([#140](https://github.com/mindcockpit-ai/cognitive-core/issues/140)) ([87b925d](https://github.com/mindcockpit-ai/cognitive-core/commit/87b925db5bfe8e0d37c2b6cfb681e9c724990b51))
* **skills:** project-board propose — smart implementation prompt generator ([#140](https://github.com/mindcockpit-ai/cognitive-core/issues/140)) ([1084485](https://github.com/mindcockpit-ai/cognitive-core/commit/1084485962fc48f787e4476dea61a2694a488690))


### Bug Fixes

* **adapters:** remove duplicate skill registration in Claude adapter ([f275832](https://github.com/mindcockpit-ai/cognitive-core/commit/f2758323628b89edf6fb26060b324898c89891f7))
* **adapters:** remove duplicate skill registration in Claude adapter ([9577a2e](https://github.com/mindcockpit-ai/cognitive-core/commit/9577a2ec5758e8c3d8d858bdad3e09d0680a1e7c)), closes [#147](https://github.com/mindcockpit-ai/cognitive-core/issues/147)
* **adapters:** resolve merge conflict with main ([ccd141d](https://github.com/mindcockpit-ai/cognitive-core/commit/ccd141d2b6b1bee3d7fbafac4b854ab47fe8cf23))
* **cicd:** migrate board automation to GitHub App token ([#180](https://github.com/mindcockpit-ai/cognitive-core/issues/180)) ([8c42dd4](https://github.com/mindcockpit-ai/cognitive-core/commit/8c42dd48b6d71505e94e2e070e93fee29c875fe7))
* **cicd:** replace heredoc with string concat in closure guard comment ([35b6a21](https://github.com/mindcockpit-ai/cognitive-core/commit/35b6a211f4ae722e0dd238f830aa87000d49d872))
* **ci:** resolve security hook test failures and board automation errors ([1b25b53](https://github.com/mindcockpit-ai/cognitive-core/commit/1b25b531ea787f750811662edb34caca424cfd33))
* **claude-adapter:** create .claude/commands/ stubs for user-invocable skills ([b8952f5](https://github.com/mindcockpit-ai/cognitive-core/commit/b8952f55b6403548496728313cba27bfbee7fb3d)), closes [#146](https://github.com/mindcockpit-ai/cognitive-core/issues/146)
* **claude-adapter:** create .claude/commands/ stubs for user-invocable skills ([36b8a22](https://github.com/mindcockpit-ai/cognitive-core/commit/36b8a22b10807082bd9741fa673792146625df6f)), closes [#146](https://github.com/mindcockpit-ai/cognitive-core/issues/146)
* **install:** clean orphaned command stubs during update ([#147](https://github.com/mindcockpit-ai/cognitive-core/issues/147)) ([2035cd2](https://github.com/mindcockpit-ai/cognitive-core/commit/2035cd24dd071b9cb94d23e665f2243007d7f8d6))
* **jira:** convert markdown to proper ADF in issue create and comment ([2364d76](https://github.com/mindcockpit-ai/cognitive-core/commit/2364d765b300ba6544557f56599bd1dacc8d07d3)), closes [#145](https://github.com/mindcockpit-ai/cognitive-core/issues/145)
* **jira:** migrate to /rest/api/3/search/jql endpoint ([#160](https://github.com/mindcockpit-ai/cognitive-core/issues/160)) ([29b5f5a](https://github.com/mindcockpit-ai/cognitive-core/commit/29b5f5a5796c14ad106991e4a057b2e3bd517663)), closes [#150](https://github.com/mindcockpit-ai/cognitive-core/issues/150)
* **plugin,docs:** sync missing hooks + agent health docs ([#164](https://github.com/mindcockpit-ai/cognitive-core/issues/164), [#165](https://github.com/mindcockpit-ai/cognitive-core/issues/165)) ([#179](https://github.com/mindcockpit-ai/cognitive-core/issues/179)) ([26167be](https://github.com/mindcockpit-ai/cognitive-core/commit/26167be05ea301e3f1f63892967888f8abf58f30))
* **security:** closure guard review fixes — uppercase X, audit log, test gaps ([#182](https://github.com/mindcockpit-ai/cognitive-core/issues/182)) ([#186](https://github.com/mindcockpit-ai/cognitive-core/issues/186)) ([5f23cc0](https://github.com/mindcockpit-ai/cognitive-core/commit/5f23cc0ed459e1e3265bf2922476f82ef4cb11a8))
* **security:** deterministic closure guard for pb_issue_close ([#182](https://github.com/mindcockpit-ai/cognitive-core/issues/182)) ([#183](https://github.com/mindcockpit-ai/cognitive-core/issues/183)) ([ea31144](https://github.com/mindcockpit-ai/cognitive-core/commit/ea311444db6af62b79e2a5d8b3ee6e8db01ea015))
* **skills:** provider browse URLs + security hardening ([#161](https://github.com/mindcockpit-ai/cognitive-core/issues/161)) ([#166](https://github.com/mindcockpit-ai/cognitive-core/issues/166)) ([b950559](https://github.com/mindcockpit-ai/cognitive-core/commit/b950559cb403cc9196dc209645c861c573f5bb1d))
* **skills:** resolve code review findings — POSIX regex, provider consistency ([08b2cde](https://github.com/mindcockpit-ai/cognitive-core/commit/08b2cdeee16cb26ff9cd60b18c11bb615571ffe2))
* **skills:** resolve propose verification gaps — recipe ref, provider support, business mode ([764f6cd](https://github.com/mindcockpit-ai/cognitive-core/commit/764f6cdbe2ff59add288def4e5c7b7794ed4fb17))
* **tests:** clean Section 32 grep pipeline ([#182](https://github.com/mindcockpit-ai/cognitive-core/issues/182)) ([#191](https://github.com/mindcockpit-ai/cognitive-core/issues/191)) ([d5a83f5](https://github.com/mindcockpit-ai/cognitive-core/commit/d5a83f5094df8514ec5bcc5a1bc4dedd05d29e60))
* **tests:** replace vacuous ADF assertion with real exit-code check ([#182](https://github.com/mindcockpit-ai/cognitive-core/issues/182)) ([#190](https://github.com/mindcockpit-ai/cognitive-core/issues/190)) ([35ced3f](https://github.com/mindcockpit-ai/cognitive-core/commit/35ced3f71430cac05851d7067662379bf882fc33))
* **tests:** resolve ShellCheck warnings in suite 15 — unused vars, redirect order ([8d2e0e5](https://github.com/mindcockpit-ai/cognitive-core/commit/8d2e0e56a0f9e3ee5e92c2ab9fb8df007ff7264d))

## [1.2.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.1.0...v1.2.0) (2026-03-23)

### Features

* **install:** gitignore policy — base template (16 IDEs, 3 OS families, IaC secrets) + 11 language-pack fragments, auto-merged on install/update ([docs](docs/GITIGNORE_POLICY.md))
* **install:** add struts-jsp to language menu with lint/test case branch
* **tests:** add test suite 15-gitignore-policy.sh (138 assertions across 8 test categories)
* **tests:** total assertions now 809 across 16 suites (up from 528 across 13)

### Bug Fixes

* **install:** fix unbound variable in merge_gitignore_rules when 3rd parameter omitted
* **install:** fix duplicate section headers on incremental update re-runs
* **rust:** comment out Cargo.lock (commit for binaries, ignore for libraries per official guidance)
* **csharp:** remove Visual Studio/Rider pattern duplicates already covered by base template

## [1.1.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v1.0.0...v1.1.0) (2026-03-18)


### Features

* **adapters:** expose shared MCP server for Claude Code ([#88](https://github.com/mindcockpit-ai/cognitive-core/issues/88)) ([23cbabb](https://github.com/mindcockpit-ai/cognitive-core/commit/23cbabb7c53c0cb8135cf46803107630c059a9b0))
* **agents:** formalize information provenance with W3C PROV vocabulary ([#89](https://github.com/mindcockpit-ai/cognitive-core/issues/89)) ([af6d98c](https://github.com/mindcockpit-ai/cognitive-core/commit/af6d98ca680bcb03fa145ff1676b6456575f81c6))
* **agents:** formalize session lifecycle with A2A-inspired state machine ([#90](https://github.com/mindcockpit-ai/cognitive-core/issues/90)) ([724be7f](https://github.com/mindcockpit-ai/cognitive-core/commit/724be7f00429fb995112403443ac35a5b702571e))
* **skills:** add batch-review skill with 3-tier processing strategy ([#87](https://github.com/mindcockpit-ai/cognitive-core/issues/87)) ([c4c10f2](https://github.com/mindcockpit-ai/cognitive-core/commit/c4c10f2e9dbe6614a832c2eecbb5c66c82710926))


### Bug Fixes

* **presentations:** apply code review fact-check corrections ([aefe572](https://github.com/mindcockpit-ai/cognitive-core/commit/aefe57203db3feec350f8a98a2e572036ac2fefe))
* **presentations:** correct skill count 46→47 (batch-review added 20th core skill) ([9d76f46](https://github.com/mindcockpit-ai/cognitive-core/commit/9d76f467cf6d0bd7d69bc5e46f54faae746d84fb))

## [1.0.0](https://github.com/mindcockpit-ai/cognitive-core/compare/v0.2.0...v1.0.0) (2026-03-18)

cognitive-core reaches v1.0.0 with 4 industry-first features, enterprise governance,
multi-adapter support, and 46 composable skills.

### Features

* **agents:** add source authority model to filter AI slop and hallucinations (0558925)
* **agents:** add team-aware estimation and research-first principle (4e3ee40)
* **skills:** enterprise board features — blocked, WIP limits, SOX approval, metrics (4f7b36e)
* **skills:** add epic decomposition, recursive verification, and PM recipes (ae3fbf1)
* **tests:** count rules, adapters, and total skills in health JSON (8d853cd)
* **cicd:** add AI moderator and welcome workflows (e6fa311)
* **#71:** add session hygiene — glymphatic cleanup for stale processes (2c3550d)
* **cicd:** install project-board-automation workflow with real project IDs (a40875c)
* **skills:** add human approval gate to project-board workflow (d7d09cd)
* **skills:** add provider abstraction to project-board and fix auto-onboard (9e9e2ad)
* **#59-#70:** certification alignment and Dennis feedback fixes (ee30925)
* **#63:** add Parsimony Principle as explicit design guideline (829d8dc)
* **packs:** add Struts + JSP language pack for legacy Java web archeology (d244584)
* **plugin:** repackage cognitive-core as Claude Code native plugin (3f16050)
* **packs:** add Spring Boot language pack with version-aware skills (v2-v4) (38a9282)
* **packs:** add Angular language pack (v18-21), fix Oracle pack, update docs (96bd4ac)
* **react,core:** add E2E testing patterns from production PoC (40754f0)
* **cicd:** add GitHub App reviewer setup guide and token utility (bd173d6)
* **adapters:** add platform adapter system with Claude + Aider support (a6c3592)
* **cicd:** add branching workflow, release notes, and PR templates (5f75d5b)
* **skills:** add Closure Guard to prevent premature issue closure (f912f14)
* **skills:** add auto-branch creation to project-board move command (cb40a43)
* **acceptance-verification:** auto-tick checkboxes on verification PASS (6ffced6)
* **project-board:** allow reopen from Done/Canceled with auto gh issue reopen (52dd568)
* **project-board:** add plan attachment, auto-sprint, and auto-assignee to move command (fbe6fa6)
* **project-board:** add cross-project contamination guard (4ad276c)
* **smoke-test:** add happy path smoke testing skill (cf1ac89)
* **lint-debt:** add lint suppression tracking skill and hook enhancement (1e93338)
* **language-packs:** add messaging skills to all language packs (e6aabd6)
* **python:** add messaging middleware patterns skill (d071967)
* **python:** modernize language pack to 3.12+ with DDD, Pydantic v2, SQLAlchemy 2.0 (5ffef4e)
* **catalog:** add collect_catalog() and catalog_description frontmatter (b7dcca3)
* **secrets:** add secrets-run/secrets-store utilities with Keychain backend (2a64357)
* add --json test output, secrets-setup skill, and website auto-update pipeline (9e1b8e7)
* **skills:** add workspace-monitor skill for runtime log and build observability (3d45184)
* **skills:** add Canceled column, transition rules, and CI workflows (c9e2a91)
* **skills:** backport TIMS project-board improvements (a8c16dd)
* add skill-updater agent and skill-sync skill (ca934d3)

### Bug Fixes

* **cicd:** respect human approval gate in PR merge and issue close automation (9197dfe)
* **cicd:** make website update workflow resilient to missing PAT (3074d27)
* **#58:** CRLF line endings break installer on Windows Git Bash (aae9dae)
* **install:** plugin-aware coexistence instead of deprecation (0d2fe02)
* correct copyright holder name in LICENSE and NOTICE (f1f894b)
* **docs:** correct skill count to 43 (19 core + 24 language/database pack) (95f8242)
* **#36:** fitness-checks.sh fails on large codebases (cbc2210)
* remove unused legacy color aliases for ShellCheck (e57992d)
* use CLAUDE_PROJECT_DIR to isolate security hook tests from repo config (ed056a9)
* resolve pre-existing CI failures (f742493)
* exclude docs/examples/tests from security scan false positives (e19a37b)
* **tests:** resolve SIGPIPE false-positive in frontmatter validation (57d60f2)
* **tests:** resolve shellcheck SC2034 warnings for unused variables (6dbfd02)
* auto-add security.log to .gitignore during install and update (56e9615)

### Documentation

* add board workflow governance research paper (a5ee6f6)
* add detailed research papers for 4 novel features (f8e7abc)
* add landing page screenshot to README (dc100c3)
* add landing page screenshot for README (995cc7e)
* issue #76 deployment verification screenshot (79664a2)
* add email templates (DE/SK, formal/informal) and strategic README sections (d42140e)
* complete recipes section — 10 step-by-step guides for beginners (9176992)
* issue #76 deployment verification screenshot (3b06ab7)
* issue #76 deployment verification screenshot (9aca74e)
* add screenshot evidence workflow for issue verification (6aa685b)
* add coordinator autonomous workflow recipe (48c09b2)
* add Phase 1 recipes for Wednesday presentation (910c1bb)
* add legacy enterprise stacks analysis for software archeology (96bf2f8)
* add Community section with GitHub Discussions link (14e2e1c)
* add brand guidelines extracted from multivac42.ai (2e710c7)
* reference Agent Learning Framework RFC in roadmap (#32) (dd242ac)
* add headless browser implementation guide (9ecd03d)
* update documentation to reflect current feature inventory (2c330c5)
* add Framework Health screenshot to README (d7473af)

### Highlights

* **Source Authority Model (T1-T5)** — 5-tier research quality classification, AI slop filtering
* **Team-Aware Estimation** — human+AI critical path, no more fictional developer-days
* **Graduated Fitness Gates** — quality thresholds 60% → 95% across the pipeline
* **Recursive Epic Verification** — criteria-level verification with evidence gathering
* **SOX-Compliant Board Workflow** — approval gate, WIP limits, different-approver enforcement
* **Multi-Adapter** — Claude Code, Aider+Ollama, IntelliJ+DevoxxGenie (VS Code, Eclipse planned)
* **46 Skills** — 19 core + 26 language-pack + 1 database-pack
* **10 Specialist Agents** — hub-and-spoke coordination with smart delegation
* **13 Test Suites, 525+ Tests** — all passing
