oi := env("OI", "oi")

# dump extension_api.json from Godot
# pass `docs` to keep the doc strings
api mode="":
	cd godot && godot --headless --dump-extension-api{{ if mode == "docs" { "-with-docs" } else { "" } }}
	{{oi}} run gen
	{{oi}} exec < godot/api_sizes.check

# build an example's extension into its lib/
build name:
	@test -f godot/api_index.json || just api
	{{oi}} build examples/{{name}}/src --lib -o examples/{{name}}/lib/liboi.so

# run an example headless
run name: (build name)
	@test -f examples/{{name}}/.godot/extension_list.cfg || just import {{name}}
	godot --headless --path examples/{{name}} --quit

# build an example opted into `libgodot.host!()` as an executable at lib/oi, which runs Godot off $LIBGODOT
exe name: (build name)
	{{oi}} build examples/{{name}}/src -o examples/{{name}}/lib/oi

# run an example's host executable headless
host name: (exe name)
	examples/{{name}}/lib/oi --headless --path examples/{{name}} --quit

# export an example to dist/
ship name: (exe name)
	mkdir -p examples/{{name}}/dist && rm -f examples/{{name}}/dist/{{name}}.pck
	examples/{{name}}/lib/oi --headless --path examples/{{name}} --export-pack Linux dist/{{name}}.pck \
		|| test -s examples/{{name}}/dist/{{name}}.pck
	cp examples/{{name}}/lib/oi examples/{{name}}/dist/{{name}}
	cp "$LIBGODOT_RELEASE" examples/{{name}}/dist/libgodot.so

# create lib/libgodot.a
archive name:
	mkdir -p examples/{{name}}/lib && rm -f examples/{{name}}/lib/libgodot.a
	find "$(dirname "$LIBGODOT_A")/obj" -name "*$(basename "$LIBGODOT_A" | sed 's/^libgodot//')" \
		| xargs llvm-ar qcL examples/{{name}}/lib/libgodot.a "$LIBGODOT_A"

# build an example opted into `linked.host!()` as one executable at lib/oi with Godot linked in, then diff a headless run against its expected.txt
linked name:
	@test -f examples/{{name}}/lib/libgodot.a || just archive {{name}}
	OI_PATH=examples/{{name}}/lib {{oi}} build examples/{{name}}/src -o examples/{{name}}/lib/oi
	examples/{{name}}/lib/oi --headless --path examples/{{name}} --quit 2>&1 | just _expect {{name}}

# let the editor register the extension
import name: (build name)
	godot --headless --path examples/{{name}} --import

# open an example in the editor
# pass `host` to run the editor as the host executable, whose Run respawns the host, without hot reload of its classes
edit name mode="": (build name)
	if [ "{{mode}}" = host ]; then just exe {{name}} && examples/{{name}}/lib/oi --editor --path examples/{{name}}; \
	else godot --editor --path examples/{{name}}; fi

# diff an example's smoke output, then editor.gd's stdout under the editor, against its expected.txt
# pass `host` to diff the same through `just host`, then run its frame-stepped `test!`s (needs $LIBGODOT)
# pass `ship` to diff the shipped game from `just ship`
test name mode="":
	{ just run {{name}}; godot --headless --editor --path examples/{{name}} -s res://editor.gd 2>/dev/null; } 2>&1 | just _expect {{name}}
	if [ "{{mode}}" = host ]; then \
		{ just host {{name}}; examples/{{name}}/lib/oi --headless --editor --path examples/{{name}} -s res://editor.gd 2>/dev/null; } 2>&1 \
			| just _expect {{name}}; \
		{{oi}} test examples/{{name}}/src; \
	fi
	if [ "{{mode}}" = ship ]; then \
		just ship {{name}} && { (cd examples/{{name}}/dist && stdbuf -oL ./{{name}} --headless --quit); \
			examples/{{name}}/lib/oi --headless --editor --path examples/{{name}} -s res://editor.gd 2>/dev/null; } 2>&1 \
			| just _expect {{name}}; \
	fi

# keep stdin's oi:/gd:/WARNING: lines minus `oi: process` and diff them against an example's expected.txt
_expect name:
	@grep -E '^(oi|gd|WARNING): ' | grep -v '^oi: process ' \
		| sed -E 's/Godot [0-9]+\.[0-9]+\.[0-9]+.*/Godot x.y.z/' | diff -u examples/{{name}}/expected.txt -
