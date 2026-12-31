import sys
import xml.etree.ElementTree as ET
from pathlib import Path


ANDROID = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ANDROID)


def android_attr(name):
    return f"{{{ANDROID}}}{name}"


def configure_manifest(manifest_path):
    tree = ET.parse(manifest_path)
    root = tree.getroot()
    application = root.find("application")
    if application is None:
        raise RuntimeError("Generated AndroidManifest.xml has no application element.")

    main_activity = next(
        (
            activity
            for activity in application.findall("activity")
            if activity.get(android_attr("name"), "").endswith("MainActivity")
        ),
        None,
    )
    if main_activity is None:
        raise RuntimeError("Generated AndroidManifest.xml has no MainActivity.")
    main_activity.set(android_attr("launchMode"), "singleTask")
    # MIUI / HyperOS floating windows resize the activity; without these flags
    # the window is letterboxed and renders black.
    main_activity.set(android_attr("resizeableActivity"), "true")
    main_activity.set(android_attr("supportsPictureInPicture"), "false")
    has_multi_resume = any(
        meta.get(android_attr("name")) == "android.allow_multiple_resumed_activities"
        for meta in application.findall("meta-data")
    )
    if not has_multi_resume:
        multi_resume = ET.Element("meta-data")
        multi_resume.set(android_attr("name"), "android.allow_multiple_resumed_activities")
        multi_resume.set(android_attr("value"), "true")
        application.insert(0, multi_resume)

    share_targets = [
        ("android.intent.action.SEND", "image/*"),
        ("android.intent.action.SEND", "text/plain"),
        ("android.intent.action.SEND_MULTIPLE", "image/*"),
        ("android.intent.action.SEND_MULTIPLE", "text/plain"),
    ]

    for action_name, mime_type in share_targets:
        exists = any(
            any(action.get(android_attr("name")) == action_name for action in intent_filter.findall("action"))
            and any(data.get(android_attr("mimeType")) == mime_type for data in intent_filter.findall("data"))
            for intent_filter in main_activity.findall("intent-filter")
        )
        if exists:
            continue
        intent_filter = ET.SubElement(main_activity, "intent-filter")
        ET.SubElement(intent_filter, "action", {android_attr("name"): action_name})
        ET.SubElement(intent_filter, "category", {android_attr("name"): "android.intent.category.DEFAULT"})
        ET.SubElement(intent_filter, "data", {android_attr("mimeType"): mime_type})

    ucrop_activity = next(
        (
            activity
            for activity in application.findall("activity")
            if activity.get(android_attr("name")) == "com.yalantis.ucrop.UCropActivity"
        ),
        None,
    )
    if ucrop_activity is None:
        ucrop_activity = ET.SubElement(application, "activity")
    ucrop_activity.set(android_attr("name"), "com.yalantis.ucrop.UCropActivity")
    ucrop_activity.set(android_attr("screenOrientation"), "portrait")
    ucrop_activity.set(android_attr("theme"), "@style/Theme.AppCompat.Light.NoActionBar")

    ET.indent(tree, space="    ")
    tree.write(manifest_path, encoding="utf-8", xml_declaration=True)


if __name__ == "__main__":
    manifest = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("android/app/src/main/AndroidManifest.xml")
    configure_manifest(manifest)
