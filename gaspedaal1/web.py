from pathlib import Path
import plistlib
import html

folder = Path.cwd()
links = []

# Read all .webloc files
for file in sorted(folder.glob("*.webloc")):
    with file.open("rb") as f:
        data = plistlib.load(f)

    url = data.get("URL")
    if url:
        links.append((file.stem, url))

# Generate HTML links
items = "\n".join(
    '<li><a href="{}" target="_blank">{}</a></li>'.format(
        html.escape(url, quote=True),
        html.escape(name)
    )
    for name, url in links
)

# Create HTML page
page = """
<!DOCTYPE html>
<html>
<head>
<meta charset="UTF-8">
<title>Bookmarks</title>
<style>
body {
    font-family: Arial, sans-serif;
    max-width: 800px;
    margin: 50px auto;
    padding: 20px;
}
li { margin: 12px 0; }
a { color: #0066cc; text-decoration: none; }
a:hover { text-decoration: underline; }
</style>
</head>
<body>
<h1>Bookmarks</h1>
<ul>
<!-- LINKS -->
</ul>
</body>
</html>
"""


page = page.replace("<!-- LINKS -->", items)

(folder / "index.html").write_text(page, encoding="utf-8")

print(f"Created index.html with {len(links)} links.")
