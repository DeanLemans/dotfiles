import email
import email.policy
import mailbox
from collections.abc import Iterator
from datetime import UTC, datetime
from pathlib import Path
from subprocess import run

from my.core.cachew import mcachew
from promnesia.common import Loc, Source, Visit, iter_urls
from promnesia.sources import auto, browser, github, reddit, takeout
from promnesia.sources.html import extract_urls_from_html

HOME = Path.home()
MAIL = [HOME / ".thunderbird/7uuzgwg3.default-default/ImapMail/imap.mailbox.org" / box for box in ("INBOX", "Sent")]


def index_github():
    # my.github.all crashes w/o the big official export from github settings
    from my.github import gdpr

    if not gdpr.inputs():
        gdpr.events = lambda: iter(())
    yield from github.index()


def index_fish():
    # hpi only has bash + zsh
    for line in (HOME / ".local/share/fish/fish_history").read_text().splitlines():
        key, _, value = line.partition(": ")
        if key == "- cmd":
            command = value.replace("\\n", "\n")
        elif key == "  when":
            for url in iter_urls(command):
                if "://" in url:  # install.sh counts as website otherwise
                    yield Visit(url, datetime.fromtimestamp(int(value), UTC), Loc.make("fish"), context=command)


def index_commits():
    # my.coding.commits crashes on shallow clones + misses new commits until the next fetch
    def git(repo, *command):
        return run(["git", "-C", repo, *command], capture_output=True, text=True).stdout.strip()

    for repo in (HOME / ".local/share/chezmoi", *(HOME / "repositories").iterdir()):
        website = git(repo, "remote", "get-url", "origin").replace(":", "/").replace("git@", "https://").removesuffix(".git")
        for commit in git(repo, "log", "--all", f"--author={git(HOME, 'config', '--global', 'user.email')}", "--format=%H %ct %B%x00").split("\0"):
            if "://" in commit:
                commit_hash, seconds, message = commit.split(maxsplit=2)
                for url in iter_urls(message):
                    if "://" in url:
                        yield Visit(url, datetime.fromtimestamp(int(seconds), UTC), Loc.make(f"commit in {repo.name}", f"{website}/commit/{commit_hash}"), context=message)


def index_discord():
    from my.discord.data_export import messages

    for message in messages():
        for url in iter_urls(message.content):
            if "://" in url:
                yield Visit(url, message.timestamp, Loc.make(message.channel.description, message.link), context=message.content)


# takes 10+ seconds ∴ only again when there is new mail
@mcachew(depends_on=lambda: [box.stat().st_mtime for box in MAIL])
def index_mail() -> Iterator[Visit]:
    for box in MAIL:
        for mail in mailbox.mbox(box, lambda file: email.message_from_binary_file(file, policy=email.policy.default), create=False):
            deleted = int(mail["X-Mozilla-Status"] or "0", 16) & 8  # stays in the file until betterbird compacts it
            newsletter = "List-Unsubscribe" in mail or any(name in mail["From"] for name in ("todoist", "perfectlyimperfect"))
            body = mail.get_body(("html", "plain"))
            if deleted or newsletter or not (body and mail["Date"] and mail["Message-ID"]):
                continue
            text = body.get_content()
            urls = extract_urls_from_html(text) if body.get_content_subtype() == "html" else ((url, "") for url in iter_urls(text))
            open_mail = Loc.make(mail["Subject"] or "no subject", "mid:" + mail["Message-ID"].strip("<> "))
            for url, link_text in dict(urls).items():
                if url.startswith("http"):
                    yield Visit(url, mail["Date"].datetime.astimezone(), open_mail, context=f"{mail['From']}: {mail['Subject']}\n{link_text.strip()}")


SOURCES = [
    Source(browser.index, name="floorp"),
    Source(index_fish, name="fish"),
    Source(index_mail, name="mail"),
    Source(index_commits, name="commits"),
    Source(
        auto.index,
        f"{HOME}/repositories/deanlemans.github.io/content/",
        name="pkm",
        ignored=["*/.obsidian/*", "*.trash/*"],
    ),
    Source(
        auto.index,
        f"{HOME}/Downloads",
        name="fuck ass downloads folder",
        ignored=["*/.tagstudio/*", "*.iso", "*.zip", "*.tar*", "*.AppImage", "*.pkg.tar*", "*.mp4", "*.mkv", "*.json", "*.jsond", "*.import", "*.py", "*.tmp", "*.ts", "*.css", "*.js", "*.lmu", "*.tsx", "*.mjs", "*.xyz", "*.ttf", "*.TTF", "*.ttc", "*.otf", "*.win", "*.png", "*.bmp", "*.jpg", "*.jpeg", "*.gif", "*.svg", "*.aseprite", "*.wav", "*.ogg", "*.mp3", "*.mid", "*.uid", "*.lock", "*.mca", "*.dat", "*.olid", "*.yamld", "*.x86_64"],
    ),
    Source(
        auto.index,
        f"{HOME}/repositories/nexus",
        name="shared projects folder",
        ignored=["*/.obsidian/*", "*.trash/*", "*/node_modules/*", "*.ts", "*.tsx", "*.js", "*.mjs", "*.json", "*.css", "*.scss", "*.import", "*.png"],
    ),
]
# folders in ~/backups, see promnesia-export. empty = crash or warnings every hour ∴ skipped
SOURCES += [
    Source(index, name=name)
    for name, index in (("google", takeout.index), ("reddit", reddit.index), ("github", index_github), ("discord", index_discord))
    if any((HOME / "backups" / name).glob("*"))
]
HOST = "127.0.0.1"
PORT = 13131
