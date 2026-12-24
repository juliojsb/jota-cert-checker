# jota-cert-checker

## Description

Check SSL certificate expiration date of a list of sites.

The script comes in three flavours: bash, python and PowerShell, which you can use as you prefer.

It can be launched in two modes:

* **Terminal**: output is displayed in your terminal.
* **HTML**: the script generates an HTML file (called **certs_check.html** by default) that can be opened with your browser. 

Optionally, you can also embed the HTML and send it via:

* **Email**: you will need to install **mutt** if you use this option with the bash script. The PowerShell version only needs a mail server.
* **Slack**: install **imgkit** via pip and **wkhtmltopdf** using your distribution package manager (in RHEL/CentOS you will need to enable EPEL first) Don't forget to configure the **slack_token** variable. The Python version of the script doesn't currently support slack. The PowerShell version has different requirements, see [PowerShell](#powershell).

## Usage

For example, we have the following file called sitelist that contains a list of domains with the HTTPS port, one domain per line:

```
linux.com:443
kernel.org:443
gnu.org:443
debian.org:443
ubuntu.com:443
github.com:443
google.es:443
redhat.com:443
superuser.com:443
youtube.com:443
stackoverflow.com:443
stackexchange.com:443
wikipedia.org:443
python.org:443
codecademy.com:443
packtpub.com:443
reddit.com:443
mysql.com:443
```

In the following cases I modified the variables **warning_days** and **alert_days** for sample purposes. 

To launch the script in terminal mode:
```bash
./jota-cert-checker.sh -f sitelist -o terminal
```
We get the following output in our terminal:

![screenshot from 2018-02-11 20-33-06](https://user-images.githubusercontent.com/12804701/36077449-5f85d338-0f6b-11e8-991d-1ffef916d4b6.png)

The python version can be launched similarly:

```bash
./jota-cert-checker.py -f sitelist -o terminal
```

Generating the following output:

![Screenshot from 2025-07-17 14-03-24](https://github.com/user-attachments/assets/bf879a8f-479d-4ecd-b6fb-2e32ed57f83a)

In HTML mode:
```bash
./jota-cert-checker.sh -f sitelist -o html
```
We get the following output:

![screenshot from 2018-02-11 20-29-44](https://user-images.githubusercontent.com/12804701/36077452-6c282e4c-0f6b-11e8-966b-f3d863298586.png)

In HTML mode and sending the result to an email:
```bash
./jota-cert-checker.sh -f sitelist -o html -m mail@example.com
```
Checking our email we will see:

![screenshot from 2018-02-11 20-30-11](https://user-images.githubusercontent.com/12804701/36078161-891bb566-0f73-11e8-984c-1cd65127a8e4.png)

Also in HTML mode and sending the result to a slack channel:
```bash
./jota-cert-checker.sh -f sitelist -o html -s my_slack_channel
```

## PowerShell

`jota-cert-checker.ps1` is a port of the bash script. It doesn't need openssl, mutt or Python. It is written for Windows PowerShell 5.1 and PowerShell 7+, and has been tested with PowerShell 7.4 on Linux.

It uses the same sitelist file. The port is optional (443 by default), and blank lines and lines starting with `#` are ignored.

If Windows blocks the downloaded script, unblock it first:
```powershell
Unblock-File .\jota-cert-checker.ps1
```

Terminal mode:
```powershell
.\jota-cert-checker.ps1 -f sitelist -o terminal
```

HTML mode. The report is saved next to the script:
```powershell
.\jota-cert-checker.ps1 -f sitelist -o html
```

HTML mode, sending the result to an email:
```powershell
.\jota-cert-checker.ps1 -f sitelist -o html -m mail@example.com -MailFrom certs@example.com -SmtpServer smtp.example.com
```

If your mail server needs encryption (STARTTLS) and a login:
```powershell
.\jota-cert-checker.ps1 -f sitelist -o html -m mail@example.com -MailFrom certs@example.com -SmtpServer smtp.example.com -SmtpPort 587 -SmtpUseSsl -SmtpCredential (Get-Credential)
```

HTML mode, sending the result to a Slack channel:
```powershell
$env:slack_token = 'your_slack_token'
.\jota-cert-checker.ps1 -f sitelist -o html -s C0123456789
```
Use the channel **ID**, not its name. The token needs the `files:write` scope, and the app must be a member of the channel. The report is sent as an image if Edge or Chrome is installed, and as an HTML file otherwise.

### Options

| Option | Description | Default |
| --- | --- | --- |
| `-f`, `-SiteList` | File with the list of sites | |
| `-o`, `-Output` | `terminal` or `html` | `terminal` |
| `-m`, `-MailTo` | Mail address to send the report to (HTML mode only) | |
| `-s`, `-SlackChannel` | Slack channel ID to send the report to (HTML mode only) | |
| `-h`, `-Help` | Show the help | |
| `-WarningDays` | Days left at which the status becomes Warning | `300` |
| `-AlertDays` | Days left at which the status becomes Alert | `150` |
| `-ShowPort` | Show `host:port` instead of the host only | off |
| `-TimeoutSeconds` | Connection timeout | `5` |
| `-HtmlFile` | HTML report file | `certs_check.html` |
| `-ImgFile` | Image file for Slack | `certs_check.png` |
| `-SlackToken` | Slack token | `slack_token` variable |
| `-SmtpServer` | Mail server | `localhost` |
| `-SmtpPort` | Mail server port | `25` |
| `-SmtpUseSsl` | Use STARTTLS | off |
| `-SmtpCredential` | Mail server user and password | |
| `-MailFrom` | Sender address | `jota-cert-checker@example.com` |

The environment variables `warning_days`, `alert_days`, `html_file`, `img_file` and `slack_token` also work.

Public certificates issued since March 15, 2026 last 200 days at most, so with the default thresholds they never show as Ok. Lower values are more useful:
```powershell
.\jota-cert-checker.ps1 -f sitelist -WarningDays 30 -AlertDays 14
```

To see why a site shows as Unknown, add `-Verbose`.

## Docker
You can also use the bash script inside a docker container. Just modify the following files as you need:

* `ssmpt.conf`: specify the mail server (I included gmail as example), mail account and password.
* `crontab.txt`: specify the mail account and crontab config. By default the script runs everyday at 08AM

### Build & Run

Once you hace customized the config files, build the image:
```bash
docker build -t jota-cert-checker .
```
Then run it:
```bash
docker run --name jota-cert-checker -d jota-cert-checker
```
Once running, you can enter the container and operate as you need:
```bash
docker exec -it jota-cert-checker bash
```
```bash
bash-5.1# crontab -l
0 8 * * * /home/jota/jota-cert-checker.sh -f sitelist -o html -m mail@example.com
bash-5.1# ./jota-cert-checker.sh -f sitelist -o terminal

| SITE                      | EXPIRATION DAY            | DAYS LEFT  | STATUS   
| linux.com                 | Oct 19 00:02:05 2022 GMT  | 68         | Alert    
| kernel.org                | Oct 17 18:03:22 2022 GMT  | 66         | Alert    
| gnu.org                   | Sep 14 22:42:29 2022 GMT  | 34         | Alert    
| debian.org                | Nov  9 00:15:51 2022 GMT  | 89         | Alert    
| ubuntu.com                | Oct 16 10:20:35 2022 GMT  | 65         | Alert    
| github.com                | Mar 15 23:59:59 2023 GMT  | 216        | Warning  
| google.es                 | Oct 10 08:27:29 2022 GMT  | 59         | Alert    
| redhat.com                | Mar 29 23:59:59 2023 GMT  | 230        | Warning  
| superuser.com             | Oct 18 16:09:00 2022 GMT  | 67         | Alert    
| youtube.com               | Oct 10 08:18:56 2022 GMT  | 59         | Alert    
| stackoverflow.com         | Oct 18 16:09:00 2022 GMT  | 67         | Alert    
| stackexchange.com         | Oct 18 16:09:00 2022 GMT  | 67         | Alert    
| wikipedia.org             | Nov 17 23:59:59 2022 GMT  | 98         | Alert    
| python.org                | Oct 24 15:59:15 2022 GMT  | 73         | Alert    
| codecademy.com            | Jul 11 23:59:59 2023 GMT  | 334        | Ok       
| packtpub.com              | May  7 23:59:59 2023 GMT  | 269        | Warning  
| reddit.com                | Dec 30 23:59:59 2022 GMT  | 141        | Alert    
| mysql.com                 | Feb 25 23:59:59 2023 GMT  | 198        | Warning  

 STATUS LEGEND
 Ok       - More than 300 days left until the certificate expires
 Warning  - The certificate will expire in less than 300 days
 Alert    - The certificate will expire in less than 150 days
 Expired  - The certificate has already expired
 Unknown  - The site with defined port could not be reached
```


## Kubernetes
You can also run the bash script as a CronJob. Go to the `kubernetes` folder and modify the following files as you need:

* `configmap.yaml`: specify the list of sites, the recipient (`MAIL_TO`), the sender (`EMAIL`) and the **warning_days** and **alert_days** thresholds.
* `secret.yaml`: specify the mail server (gmail is included as an example), mail account and password. Don't commit this file once it is filled in.
* `cronjob.yaml`: specify your image and the schedule. By default the script runs every day at 08AM, Europe/Madrid time. The `timeZone` field requires Kubernetes 1.27 or later.

### Build & Deploy

Once you have customized the config files, build the image and push it to your registry:
```bash
docker build -t registry.example.com/jota-cert-checker:1.1.0 .
docker push registry.example.com/jota-cert-checker:1.1.0
```
Then deploy it:
```bash
kubectl apply -k .
```
To launch it without waiting for the schedule:
```bash
kubectl -n cert-checker create job --from=cronjob/jota-cert-checker test-run
kubectl -n cert-checker logs -f job/test-run
```
The log shows the results table and ends with `Report sent to <mail>`. If the mail can't be sent, the job is marked as failed.

To repeat the test, delete the previous job first:
```bash
kubectl -n cert-checker delete job test-run
```
To change the sites or thresholds, edit `configmap.yaml` and run `kubectl apply -k .` again. You don't need to rebuild the image.

To remove everything, including the `cert-checker` namespace:
```bash
kubectl delete -k .
```