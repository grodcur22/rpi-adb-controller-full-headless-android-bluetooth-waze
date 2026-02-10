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
