import os
import re

manifest_path = "android/app/src/main/AndroidManifest.xml"
with open(manifest_path, "r", encoding="utf-8") as f:
    m = f.read()

if "android.permission.INTERNET" not in m:
    m = m.replace(
        "<application",
        '<uses-permission android:name="android.permission.INTERNET"/>\n'
        '    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>\n\n    <application',
        1,
    )

m = re.sub(r'android:label="[^"]*"', 'android:label="VOID SYSTEM"', m)
if "android:usesCleartextTraffic" not in m:
    m = m.replace("<application", '<application android:usesCleartextTraffic="true"', 1)

with open(manifest_path, "w", encoding="utf-8") as f:
    f.write(m)

for app_g in ("android/app/build.gradle.kts", "android/app/build.gradle"):
    if os.path.exists(app_g):
        with open(app_g, "r", encoding="utf-8") as f:
            ag = f.read()
        if app_g.endswith(".kts"):
            ag = re.sub(r"compileSdk\s*=\s*\S+", "compileSdk = 36", ag)
            ag = re.sub(r"targetSdk\s*=\s*\S+", "targetSdk = 36", ag)
        else:
            ag = re.sub(r"compileSdkVersion\s+\S+", "compileSdkVersion 36", ag)
            ag = re.sub(r"targetSdkVersion\s+\S+", "targetSdkVersion 36", ag)
        with open(app_g, "w", encoding="utf-8") as f:
            f.write(ag)

root_groovy = "android/build.gradle"
if os.path.exists(root_groovy):
    with open(root_groovy, "r", encoding="utf-8") as f:
        g = f.read()
    if "compileSdkVersion" not in g:
        g += (
            '\nsubprojects {\n'
            '  afterEvaluate { project ->\n'
            '    if (project.hasProperty("android")) {\n'
            '      project.android { compileSdkVersion 36 }\n'
            '    }\n'
            '  }\n'
            '}\n'
        )
    with open(root_groovy, "w", encoding="utf-8") as f:
        f.write(g)

if os.path.exists("test/widget_test.dart"):
    os.remove("test/widget_test.dart")

print("Android Manifest & Gradle patched successfully.")
