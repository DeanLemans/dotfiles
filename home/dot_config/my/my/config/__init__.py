# folders in ~/backups are filled by promnesia-export, google by hand
class browser:
    class export:
        export_path = "~/backups/floorp/*.sqlite"

    class active_browser:
        export_path = "~/.floorp/xt6a3kwz.default-default/places.sqlite"


class google:
    # takeout zips, history has to be json: google changed the html, parser cant read its dates anymore
    takeout_path = "~/backups/google"
    # unpacking them only works when there is more than youtube in it
    _use_zippath = True


class reddit:
    class rexport:
        export_path = "~/backups/reddit"


class github:
    export_path = "~/backups/github/*.json.gz"
    # settings > account > export account data. optional, has everything older than 90 days
    gdpr_dir = "~/backups/github/*.tar.gz"


class discord:
    class data_export:
        # package.zip from discord settings > data & privacy, no need to unpack
        export_path = "~/backups/discord"


class time:
    class tz:
        # CEST is some african timezone otherwise, 1 hour off
        force_abbreviations = ("Europe/Amsterdam",)
