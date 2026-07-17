# Library resources

Static files loaded by pipeline steps with `libraryResource()`.

```groovy
def template = libraryResource('com/ivolve/deployment-summary.md.tpl')
writeFile file: 'summary.md', text: template
```

Kept separate from `vars/` so that templates and static content are not
embedded as string literals inside Groovy — a multi-line YAML template inside a
`.groovy` file is unreadable and unlintable.

Currently empty: no step yet needs a resource. The directory is part of the
standard shared-library layout and is where notification templates and manifest
scaffolds would go.
