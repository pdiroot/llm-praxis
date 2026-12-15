# Spellbook

A web page and a JSON API with the spells of a small spellbook, from cantrips
to 9th level.

| Path | Answer |
|---|---|
| `/` | The page with the spells |
| `/spells` | The list: slug, name, level and school |
| `/spells/{slug}` | One spell, with the server and the commit that serve it |
| `/healthz` | `ok` and the commit. It does not read the data |

Run it on the machine:

```shell
printf 'listen = :8080\ndata_dir = data\naccess_log = /dev/stdout\n' >/tmp/spellbook.conf
SPELLBOOK_CONFIG=/tmp/spellbook.conf go run .
```

The pipeline tests and builds the app on each push. A deploy passes when
`/healthz` shows the new commit. On `main`, it deploys to
`test`, and a maintainer starts the deploy to `prod` by hand.

On the servers, the app runs as the user `app`. It reads
`/etc/app/app.conf`, writes `/var/log/app/access.log`, and logs its errors
to the journal of the unit `spellbook`.

## License of the Spells

This work includes material taken from the System Reference Document 5.1
("SRD 5.1") by Wizards of the Coast LLC and available at
https://dnd.wizards.com/resources/systems-reference-document. The SRD 5.1 is
licensed under the Creative Commons Attribution 4.0 International License
available at https://creativecommons.org/licenses/by/4.0/legalcode. The
descriptions in `data/spells.json` are short summaries of the SRD text.
