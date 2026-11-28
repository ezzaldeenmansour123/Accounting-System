#ifndef RUNNER_WIN32_WINDOW_H_
#define RUNNER_WIN32_WINDOW_H_

#include <windows.h>

#include <functional>
#include <memory>
#include <string>

// A class encapsulating the Win32 Window procedures for a Flutter window.
class Win32Window {
 public:
  struct Point {
    unsigned int x;
    unsigned int y;
    Point(unsigned int x, unsigned int y) : x(x), y(y) {}
  };

  struct Size {
    unsigned int width;
    unsigned int height;
    Size(unsigned int width, unsigned int height)
        : width(width), height(height) {}
  };

  Win32Window();
  virtual ~Win32Window();

  // Creates and shows a win32 window with |title| and |origin| and |size|.
  bool Create(const std::wstring& title, const Point& origin, const Size& size);

  // Show the current window.
  void Show();

  // Release the window's OS resources.
  void Destroy();

  // Returns the backing Window handle, or null if the window has not been
  // created.
  HWND GetHandle() const { return window_handle_; }

  // Sets the title of the window.
  void SetTitle(const std::wstring& title);

  // Returns the title of the window.
  std::wstring GetTitle() const { return title_; }

  // Returns the size of the window.
  Size GetSize() const;

  // Returns the client area of the window.
  RECT GetClientArea();

  // Sets the child content of the window (a Flutter view).
  void SetChildContent(HWND content);

  // If true, closing the window quits the application.
  void SetQuitOnClose(bool quit_on_close) {
    quit_on_close_ = quit_on_close;
  }

  // Returns the child content of the window.
  HWND GetChildContent() const { return child_content_; }

 protected:
  // Processes and routes incoming window messages.
  virtual LRESULT MessageHandler(HWND window,
                                 UINT const message,
                                 WPARAM const wparam,
                                 LPARAM const lparam) noexcept;

  // Called when the window is being created.
  virtual bool OnCreate();

  // Called when the window is being destroyed.
  virtual void OnDestroy();

 private:
  // Registers the window class.
  static bool RegisterWindowClass();

  // The window class name.
  static constexpr wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

  // The HWND of the window.
  HWND window_handle_ = nullptr;

  // The HWND of the child content.
  HWND child_content_ = nullptr;

  // Title of the window.
  std::wstring title_;

  // Whether closing the window quits the application.
  bool quit_on_close_ = false;

  // Function to call when the window is being created.
  friend LRESULT CALLBACK WndProc(HWND const window,
                                  UINT const message,
                                  WPARAM const wparam,
                                  LPARAM const lparam) noexcept;
};

#endif  // RUNNER_WIN32_WINDOW_H_
