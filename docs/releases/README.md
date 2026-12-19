# Release notes

Each version has a file named after it, such as `0.5.0.md`. The release workflow turns it into
the GitHub release text (download links, install steps and the SHA-256 are added for you).

Write the English list, then a line with `<!-- pt-BR -->`, then the Portuguese list:

```markdown
- **Feature** (#12): what changed, in one sentence.
<!-- pt-BR -->
- **Recurso** (#12): o que mudou, numa frase.
```

Bumping `CFBundleShortVersionString` in `Resources/Info.plist` without this file fails the pull request check.
