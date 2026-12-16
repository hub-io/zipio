package main

import (
	"fmt"
	"runtime"
	"sync"
	"syscall"
	"unsafe"

	"zipsheslom/internal/archiver"
)

const (
	idEdit1  = 101
	idEdit2  = 102
	idStatus = 103

	wmDone = wmApp + 1
)

// dialog is the single password window. Only one exists per process.
type dialog struct {
	hwnd          uintptr
	edit1, edit2  uintptr
	status        uintptr
	ok, cancel    uintptr
	font          uintptr
	scale         float64
	items         []string
	busy          bool
	statusIsError bool

	mu        sync.Mutex
	result    string
	resultErr error
}

var dlg = &dialog{}

func (d *dialog) px(v int) uintptr { return uintptr(float64(v)*d.scale + 0.5) }

// runZipDialog shows the password window and, when confirmed, creates the
// archive. It blocks until the window is closed. It returns the archive path
// (empty when cancelled) and an error when creation failed.
func runZipDialog(items []string) (string, error) {
	runtime.LockOSThread()
	pSetProcessDPIAware.Call()
	d := dlg
	d.items = items
	d.scale = 1
	if dpi, _, _ := pGetDpiForSystem.Call(); dpi != 0 {
		d.scale = float64(dpi) / 96
	}

	hInst, _, _ := pGetModuleHandleW.Call(0)
	cursor, _, _ := pLoadCursorW.Call(0, idcArrow)
	bg, _, _ := pGetSysColorBrush.Call(colorBtnFace)
	className := utf16("ZipSHeslomDialog")
	wc := wndClassEx{
		WndProc:    syscall.NewCallback(d.wndProc),
		Instance:   hInst,
		Cursor:     cursor,
		Background: bg,
		ClassName:  className,
	}
	wc.Size = uint32(unsafe.Sizeof(wc))
	if r, _, err := pRegisterClassExW.Call(uintptr(unsafe.Pointer(&wc))); r == 0 {
		return "", fmt.Errorf("RegisterClassEx: %v", err)
	}

	face := utf16("Segoe UI")
	// Negative height = character height in pixels.
	fontHeight := -int(d.px(15))
	d.font, _, _ = pCreateFontW.Call(uintptr(fontHeight), 0, 0, 0, 400, 0, 0, 0, 1, 0, 0, 5, 0, uintptr(unsafe.Pointer(face)))

	clientW, clientH := int32(d.px(420)), int32(d.px(262))
	style := uintptr(wsCaption | wsSysMenu)
	r := rect{0, 0, clientW, clientH}
	pAdjustWindowRectEx.Call(uintptr(unsafe.Pointer(&r)), style, 0, wsExDlgModalFrame)
	w, h := r.Right-r.Left, r.Bottom-r.Top
	sw, _, _ := pGetSystemMetrics.Call(smCxScreen)
	sh, _, _ := pGetSystemMetrics.Call(smCyScreen)
	x, y := (int32(sw)-w)/2, (int32(sh)-h)/3

	d.hwnd, _, _ = pCreateWindowExW.Call(
		wsExDlgModalFrame|wsExTopmost,
		uintptr(unsafe.Pointer(className)),
		uintptr(unsafe.Pointer(utf16("Vytvoriť ZIPio"))),
		style,
		uintptr(x), uintptr(y), uintptr(w), uintptr(h),
		0, 0, hInst, 0)
	if d.hwnd == 0 {
		return "", fmt.Errorf("CreateWindowEx failed")
	}
	d.build(hInst)
	pShowWindow.Call(d.hwnd, swShow)
	pSetForegroundWindow.Call(d.hwnd)
	pSetFocus.Call(d.edit1)

	var m msg
	for {
		r, _, _ := pGetMessageW.Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0)
		if int32(r) <= 0 {
			break
		}
		if ok, _, _ := pIsDialogMessageW.Call(d.hwnd, uintptr(unsafe.Pointer(&m))); ok != 0 {
			continue
		}
		pTranslateMessage.Call(uintptr(unsafe.Pointer(&m)))
		pDispatchMessageW.Call(uintptr(unsafe.Pointer(&m)))
	}
	d.mu.Lock()
	defer d.mu.Unlock()
	return d.result, d.resultErr
}

func (d *dialog) child(class, text string, style, exStyle uintptr, x, y, w, h int, id uintptr, hInst uintptr) uintptr {
	hw, _, _ := pCreateWindowExW.Call(
		exStyle,
		uintptr(unsafe.Pointer(utf16(class))),
		uintptr(unsafe.Pointer(utf16(text))),
		wsChild|wsVisible|style,
		d.px(x), d.px(y), d.px(w), d.px(h),
		d.hwnd, id, hInst, 0)
	pSendMessageW.Call(hw, wmSetFont, d.font, 1)
	return hw
}

func (d *dialog) build(hInst uintptr) {
	d.child("STATIC", fmt.Sprintf("Počet položiek: %d", len(d.items)), ssLeft, 0, 16, 14, 388, 20, 0, hInst)
	d.child("STATIC", "Použite heslo bez diakritiky a emoji.", ssLeft, 0, 16, 36, 388, 20, 0, hInst)
	d.child("STATIC", "Heslo bez diakritiky", ssLeft, 0, 16, 64, 388, 18, 0, hInst)
	d.edit1 = d.child("EDIT", "", wsTabStop|wsGroup|esPassword|esAutoHScroll, wsExClientEdge, 16, 84, 388, 24, idEdit1, hInst)
	d.child("STATIC", "Zopakujte heslo", ssLeft, 0, 16, 114, 388, 18, 0, hInst)
	d.edit2 = d.child("EDIT", "", wsTabStop|esPassword|esAutoHScroll, wsExClientEdge, 16, 134, 388, 24, idEdit2, hInst)
	d.status = d.child("STATIC", "ZipCrypto poskytuje len slabú ochranu. Názvy súborov sú viditeľné aj bez hesla.", ssLeft, 0, 16, 168, 388, 38, idStatus, hInst)
	d.ok = d.child("BUTTON", "Vytvoriť ZIP", wsTabStop|bsDefPushButton, 0, 206, 218, 110, 28, idOK, hInst)
	d.cancel = d.child("BUTTON", "Zrušiť", wsTabStop|bsPushButton, 0, 326, 218, 78, 28, idCancel, hInst)
}

func (d *dialog) setStatus(text string, isErr bool) {
	d.statusIsError = isErr
	setText(d.status, text)
}

func (d *dialog) wndProc(hwnd, message, wparam, lparam uintptr) uintptr {
	switch message {
	case wmCommand:
		switch wparam & 0xffff {
		case idOK:
			d.onOK()
			return 0
		case idCancel:
			if !d.busy {
				pDestroyWindow.Call(hwnd)
			}
			return 0
		}
	case wmClose:
		if !d.busy {
			pDestroyWindow.Call(hwnd)
		}
		return 0
	case wmDone:
		pDestroyWindow.Call(hwnd)
		return 0
	case wmDestroy:
		pPostQuitMessage.Call(0)
		return 0
	case wmCtlColorStatic:
		if lparam == d.status {
			if d.statusIsError {
				pSetTextColor.Call(wparam, 0x0000C0) // COLORREF 0x00BBGGRR = RGB(192,0,0)
			}
			pSetBkMode.Call(wparam, 1) // TRANSPARENT
			b, _, _ := pGetSysColorBrush.Call(colorBtnFace)
			return b
		}
	}
	r, _, _ := pDefWindowProcW.Call(hwnd, message, wparam, lparam)
	return r
}

func (d *dialog) onOK() {
	if d.busy {
		return
	}
	p1, p2 := getText(d.edit1), getText(d.edit2)
	if p1 == "" || p2 == "" {
		d.setStatus("Zadajte rovnaké neprázdne heslo do oboch polí.", true)
		return
	}
	if p1 != p2 {
		d.setStatus("Heslá sa nezhodujú. Skúste znova.", true)
		return
	}
	if err := archiver.ValidatePassword(p1); err != nil {
		d.setStatus(err.Error(), true)
		return
	}
	d.busy = true
	for _, h := range []uintptr{d.edit1, d.edit2, d.ok, d.cancel} {
		enable(h, false)
	}
	d.setStatus("Vytváram ZIP. Čakajte, prosím.", false)
	hwnd, items := d.hwnd, d.items
	go func() {
		path, err := archiver.Create(items, p1)
		d.mu.Lock()
		d.result, d.resultErr = path, err
		d.mu.Unlock()
		pPostMessageW.Call(hwnd, wmDone, 0, 0)
	}()
}
