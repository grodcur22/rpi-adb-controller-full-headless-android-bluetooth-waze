# Tesla Auto-Link (Raspberry Pi + Android)

This project allows me to use **Waze voice alerts and Spotify playback in my car** without relying on my personal phone for GPS or data, saving battery and avoiding wear on my main device.

The whole system is controlled by a **Raspberry Pi**, which manages an Android phone (Pixel) via USB using `adb`.

---

## 🧠 Concept

- A **dedicated Android phone** (Pixel) is permanently connected to the car via **Bluetooth**
- The phone runs:
  - **Spotify** → music playback through the car speakers
  - **Waze** → navigation and voice alerts (speed cameras, police, traffic, etc.)
- The **Raspberry Pi**:
  - Detects when the phone is connected
  - Shares its internet connection with the phone
  - Launches and monitors Spotify and Waze
  - Keeps everything alive and recovers automatically from crashes or disconnects

This way:
- I **don’t use my personal phone** for GPS or music
- I **save battery** on my main phone
- The system is fully automatic when I get in the car

---

## 🔌 Hardware Setup

- Raspberry Pi (always powered in the car)
- Android phone (Pixel)
- USB connection between Pi and phone
- Phone connected to the car via **Bluetooth audio**

---

## 🌐 Internet Sharing

The Raspberry Pi shares its internet connection with the Android phone using **gnirehtet** (reverse tethering):

- The phone does **not** use mobile data
- All traffic goes through the Pi
- Waze and Spotify work as if the phone had its own connection

---

## 🎵 Spotify + 🗺️ Waze Behavior

- Spotify is automatically launched and monitored
- If Spotify crashes or is killed, it is restarted
- Waze is kept in the foreground to ensure:
  - Voice alerts are always active
  - Navigation remains responsive
- If Waze loses focus, it is brought back automatically

---

## 🔋 Battery Management

To protect the phone battery:

- Charging is controlled via `dumpsys battery`
- Charging is paused above 80%
- Charging is resumed below 70%
- The screen brightness is minimized
- The physical screen is turned off while keeping the CPU alive

This allows the phone to stay connected **for long drives** without overheating or degrading the battery.

---

## 🔄 Reliability & Recovery

The script runs in an infinite loop and handles:

- USB disconnects
- Network tunnel failures
- App crashes
- Java / gnirehtet crashes

If something fails:
- Everything is cleaned up
- The connection is restarted automatically
- No manual intervention is required

---

## 🛠️ Technologies Used

- Bash
- ADB (Android Debug Bridge)
- gnirehtet (reverse tethering)
- Raspberry Pi (Linux)
- Android (Pixel)
- Bluetooth audio

---

## 🚗 Why This Exists

I wanted:

- Waze alerts + Spotify music
- Zero dependency on my personal phone
- No battery drain on my daily device
- A system that “just works” every time I start the car

This setup solved all of that.

---

## ⚠️ Disclaimer

This project is for personal use and experimentation.  
Use responsibly and **do not interact with devices while driving**.

---

## 📄 Full Script

```bash
#!/bin/bash

# --- CONFIGURATION ---
PIXEL_ID="18d1:4ee2" # lsusb id
WAZE_PKG="com.waze"
SPOT_PROC="com.spotify.music"
SPOTIFY_ACT="com.spotify.music/com.spotify.music.MainActivity"
GNI_DIR="/home/piprogramer/gnirehtet-java"

echo "Tesla Auto-Link v25: Spotify & Waze Full Recovery + Power Key Test"

while true; do
    pkill -9 java 2>/dev/null
    
    if ! lsusb -d $PIXEL_ID > /dev/null; then
        echo "Searching for Pixel 2..."
        sleep 5
        continue
    fi

    echo "Pixel detected. Synchronizing..."
    adb wait-for-device
    
    # --- CONFIGURATION ---
    adb shell svc power stayon usb
    adb shell settings put system screen_brightness 1 
    
    # --- BATTERY MANAGEMENT ---
    LEVEL=$(adb shell dumpsys battery | grep level | awk '{print $2}')
    [ "$LEVEL" -gt 80 ] && adb shell dumpsys battery set status 4 || adb shell dumpsys battery reset

    # --- START TUNNEL ---
    echo "Starting internet tunnel..."
    cd $GNI_DIR
    ./gnirehtet run > /home/piprogramer/gnirehtet.log 2>&1 &
    GNI_PID=$!
    cd /home/piprogramer
    sleep 15 

    # --- INITIAL LAUNCH ---
    echo "Launching applications..."
    adb shell input keyevent KEYCODE_WAKEUP 
    adb shell am force-stop com.spotify.music
    adb shell am start -n $SPOTIFY_ACT > /dev/null 2>&1
    sleep 5
    adb shell am force-stop $WAZE_PKG
    adb shell monkey -p $WAZE_PKG -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
    sleep 5
    
    # --- SCREEN LOCK TEST ---
    # This turns off the physical screen. 'stayon usb' should keep the CPU alive.
    echo "Turning off physical screen (Power Key)..."
    adb shell input keyevent 26

    # --- MONITORING LOOP ---
    while lsusb -d $PIXEL_ID > /dev/null; do
        
        # 1. CHECK NETWORK
        if ! adb shell ip addr show | grep -q "tun"; then
            echo "NETWORK DOWN: Restarting..."
            break
        fi

        # 2. MONITOR SPOTIFY
        if ! adb shell ps | grep -q "$SPOT_PROC"; then
            echo "Spotify not detected. Reopening..."
            adb shell am start -n $SPOTIFY_ACT > /dev/null 2>&1
            sleep 2
        fi

        # 3. MONITOR WAZE
        CURRENT_FOCUS=$(adb shell dumpsys window | grep mCurrentFocus)
        if [[ $CURRENT_FOCUS != *"$WAZE_PKG"* ]]; then
            echo "Bringing Waze to foreground..."
            adb shell monkey -p $WAZE_PKG -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
        fi

        # 4. BATTERY CONTROL
        LEVEL=$(adb shell dumpsys battery | grep level | awk '{print $2}')
        [ "$LEVEL" -gt 80 ] && adb shell dumpsys battery set status 4
        [ "$LEVEL" -lt 70 ] && adb shell dumpsys battery reset
        
        sleep 25
    done

    echo "Restarting connection..."
    kill $GNI_PID 2>/dev/null
    pkill -9 java 2>/dev/null
    adb shell dumpsys battery reset
    sleep 3
done
