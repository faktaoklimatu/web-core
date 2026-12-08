# Facts on climate: Web core

This repository contains the core part of our websites with climate change infographics. The mission of the whole project is to change how people talk and think about climate change and climate policies. The deployed websites can be found on [faktaoklimatu.cz](https://faktaoklimatu.cz) (in Czech, currently the biggest site), [faktyoklime.sk](https://faktyoklime.sk) (in Slovak) and [factsonclimate.org](https://factsonclimate.org) (in English, currently only a titlepage placeholder).

## Interaction with the localized repository

This repository (_web-core_) cannot (!) be built as is. It is just the core web skeleton meant to be checked out as a submodule by one of the localized repositories ([web-cz](https://github.com/faktaoklimatu/web-cz), [web-sk](https://github.com/faktaoklimatu/web-sk), [web-en](https://github.com/faktaoklimatu/web-en)). The localized repository contains the actual web content (texts, infographics, ...) while web-content provides the HTML structure. The actual build always takes place in the web-core directory, the content is only sym-linked to the folders in the parent (localized) repository.

* The localized repository always has web-core linked as a _git submodule_. That means each commit of the localized repository is bound to a particular commit of web-core.
* Therefore, if you advance web-core, this advancement will be seen as a change of a virtual file _web-core_ in the localized repository (in diff, you can see to what commit was the submodule moved).
* Note that different localized repositories (or even different branches within the same repository) can bind to different commits of web-core.
* For convenience, all Make targets in the localized repository have updating web-core as a pre-condition. Thus, building the web _from the localized repository_ always moves web-core as necessary.
  * Note: This is not done if you call Make from within web-core.
* Apart from sym-linking the content to the parent (localized) repository, several files are generated based on templates and language-specific settings in the parent repository (e.g., `_config.yml`, `humans.txt` and others).

More tips and tricks for efficient development can be found in the [Notion document](https://faktaoklimatu.notion.site/Workflow-GitHub-57f94afa90864f51845b2be4c553cb6b).

## Local website build

To build the website, a Linux environment is advisable (WSL in Windows 10 is sufficient). Currently tested systems are Ubuntu 20.10+, Fedora 33+ and Windows 10 WSL-1. There are two options to build the website: local installation or container-based installation. Don't mix local and container-based build. If you do, you may need to hard-clean the build using `make clean-build`.

### Local installation

The local installation has the following prerequisites:

* Ruby developer environment (`ruby-dev`)
* GNU Make (`make`, often included in meta-packages such as `build-essential`)
* Jekyll and Bundler (`jekyll`, `bundler`)
* Inkscape of version 1.0 or higher (`inkscape`)
* ImageMagic (`imagemagick`)

In Ubuntu 20.10 or higher, you can install all dependencies with `sudo apt install jekyll ruby bundler inkscape build-essential`. After installation, you can build the website by running `make local -j4` in the _parent localized repository_.

### Container-based installation

* For container management, use [Podman](https://podman.io) or [Docker](https://www.docker.com/)
* If your distribution uses SELinux, you may need to adjust the folder's security context with `sudo chcon -Rt container_file_t .`
* For local website serve and container management, use the Make targets `container`, `build-container` and `delete-container` in the _parent localized repository_

## Deployment

Travis CI builds every push using `.travis.global.yml` from web-core `master`, which each localized repository imports in its `.travis.yml`. The deploy commands themselves (`make deploy-production`, `make deploy-preview`) come from the web-core commit the localized repository's submodule points to.

* `master` is deployed to production on Firebase Hosting.
* Branches named `preview-*` are deployed to a Firebase Hosting preview channel by `utils/preview.sh`. The channel expires 7 days after the latest deploy. If the branch has an open pull request, the script adds a comment with the preview URL to it, or updates its earlier comment (marked `<!-- firebase-preview -->`). Without an open pull request, the URL is only printed in the Travis log.

### Travis environment variables

Set these in each localized repository (web-cz, web-sk, web-en) under _Settings → Environment Variables_ on [travis-ci.com](https://app.travis-ci.com), with _Display value in build log_ turned off:

* `FIREBASE_TOKEN`: Firebase CI token used for all deploys.
* `GITHUB_TOKEN`: GitHub token used to comment on pull requests. Without it the preview is still deployed, but no comment is posted.

`TRAVIS_REPO_SLUG`, `TRAVIS_BRANCH` and the other `TRAVIS_*` variables are set by Travis automatically. The Firebase project is read from `deploy.firebase-project` in `_config.yml`.

### Renewing `GITHUB_TOKEN`

`GITHUB_TOKEN` is a fine-grained personal access token and it expires. Once it expires, preview builds keep deploying, but the comment step fails, which makes the Travis deploy fail. To replace it:

1. Open [github.com/settings/personal-access-tokens/new](https://github.com/settings/personal-access-tokens/new). Without the link: profile picture → _Settings_ → _Developer settings_ (bottom of the sidebar) → _Personal access tokens_ → _Fine-grained tokens_ → _Generate new token_.
2. Fill in the form:
   * _Token name_: e.g. `travis-preview-comments`
   * _Expiration_: as long as the organization allows (by default at most 366 days). Put a reminder in the calendar to renew it.
   * _Resource owner_: `faktaoklimatu`. If the organization is missing from the list, an organization owner has to allow fine-grained tokens: organization _Settings_ → _Personal access tokens_ → _Settings_ → _Fine-grained tokens_ tab → _Allow access via personal access tokens_.
   * _Repository access_: _Only select repositories_ → `web-cz`, `web-sk`, `web-en`
   * _Permissions_ → _Repository permissions_ → _Pull requests_: _Read and write_. Nothing else is needed. _Metadata: Read_ is added automatically.
3. Click _Generate token_ and copy it. GitHub shows it only once.
4. If the token shows as _pending_, an organization owner has to approve it: organization _Settings_ → _Personal access tokens_ → _Pending requests_. Until then the token cannot comment.
5. In each of web-cz, web-sk and web-en, open _Settings_ on travis-ci.com and, under _Environment Variables_, delete the old `GITHUB_TOKEN` and add the new one (all branches, _Display value in build log_ off). Or with the [Travis CLI](https://github.com/travis-ci/travis.rb). `read -s` asks for the token without echoing it, so it doesn't end up in the shell history:

   ```bash
   read -rs NEW_GITHUB_TOKEN
   for repo in web-cz web-sk web-en; do
     travis env set GITHUB_TOKEN "$NEW_GITHUB_TOKEN" --private --com -r "faktaoklimatu/$repo"
   done
   unset NEW_GITHUB_TOKEN
   ```

6. Restart the latest build of any open `preview-*` pull request and check that the comment with the preview URL appears or is updated.
7. Delete the old token on GitHub, if it hasn't expired already.

Pull request comments are posted under the name of the GitHub account that owns the token.
