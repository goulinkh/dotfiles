---
name: commit-changes
description: Group current changes into logical commits following git commit message conventions
---

## What I do
- Analyze `git status` and `git diff` to understand current changes
- Group related changes into logical, atomic commits
- Write commit messages following conventional commit format
- Execute `git add` and `git commit` for each group

## Commit message format
Follow conventional commits:
```
type(scope): description

[optional body]

[optional footer]
```

Types:
- `feat` - new feature
- `fix` - bug fix
- `docs` - documentation only
- `style` - formatting, semicolons, etc.
- `refactor` - code change that neither fixes a bug nor adds a feature
- `test` - adding or correcting tests
- `chore` - build process, dependencies, etc.

Rules:
- Use imperative mood ("add" not "added")
- Keep first line under 72 characters
- Reference issues in footer when applicable
- Group by feature/bug/fix, not by file type

## Workflow
1. Run `git status` to see changed files
2. Run `git diff` to understand changes
3. Identify logical groups of related changes
4. For each group:
   - `git add <files>`
   - `git commit -m "type(scope): description"`
5. Never commit secrets, .env files, or credentials
6. Ask user for confirmation if commit includes >20 files or destructive changes
