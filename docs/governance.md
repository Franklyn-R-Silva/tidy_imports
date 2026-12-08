# Governance

tidy_imports has one maintainer,
[Franklyn R. Silva](https://github.com/Franklyn-R-Silva). This page says who
decides what, how, and what happens to the project if that person stops.

## How decisions are made

- **Anyone can propose.** A bug or an idea starts as an
  [issue](https://github.com/Franklyn-R-Silva/tidy_imports/issues), a question
  as a [discussion](https://github.com/Franklyn-R-Silva/tidy_imports/discussions).
  A large change gets an issue before the code, so the shape is agreed first
  ([CONTRIBUTING](../CONTRIBUTING.md)).
- **The maintainer decides, in public.** The decision and its reason are
  written on the issue or pull request. Asking for one to be reconsidered is
  welcome, on the same thread.
- **Code reaches `main` only through a pull request** whose required CI checks
  are green; the branch ruleset enforces it for the maintainer too.
- **Breaking changes wait for a major version.** Each major release has a plan
  issue that lists them ahead of time (3.0.0's is
  [#166](https://github.com/Franklyn-R-Silva/tidy_imports/issues/166)), and
  each one gets a line under *Breaking changes* in the
  [CHANGELOG](../CHANGELOG.md) saying what to do.
- **Direction** is written down in the [roadmap](roadmap.md).

## Roles

| Role | Who | Responsibilities |
|---|---|---|
| Maintainer | [Franklyn-R-Silva](https://github.com/Franklyn-R-Silva) | Triage issues and discussions; review and merge pull requests; cut releases; answer security reports ([SECURITY.md](../SECURITY.md)); enforce the [Code of Conduct](../CODE_OF_CONDUCT.md); keep the docs current; administer the repository and the pub.dev package. |
| Collaborator | Nobody yet | Invited by the maintainer after sustained contributions. Triages and reviews; merges once the required checks are green. |
| Contributor | Anyone who opens an issue, a discussion or a pull request | Follows [CONTRIBUTING](../CONTRIBUTING.md) and the [Code of Conduct](../CODE_OF_CONDUCT.md). |

## Continuity

The project is built so that very little is needed to carry it on:

- **Everything lives on GitHub:** the code, the issues, the discussions, the CI
  and the releases.
- **Releasing needs no secret.** Pushing a `v*` tag runs
  [`publish.yml`](../.github/workflows/publish.yml), which checks that the
  tagged commit is on `main` and passes the tests, then uploads to pub.dev
  with a short-lived OIDC token; pub.dev only accepts uploads from this
  repository. Admin access to the repository is therefore enough to triage,
  merge and release.
- **The one stored secret is optional.** `CONTEXT7_API_KEY` only asks Context7
  to re-index the docs; a release does not depend on it.
- **The code is MIT-licensed,** so anyone can fork it and carry on.

The bus factor is one: a single person knows the code well. The
[architecture notes](architecture.md) exist so that it does not take that
person to learn it.
