//
//  ContentView.swift
//  LiveContainerSwiftUI
//
//  Created by s s on 2024/8/21.
//

import Combine
import SwiftUI
import UniformTypeIdentifiers
import LocalAuthentication

class SearchContext: ObservableObject {
    @Published var query: String = ""
    @Published var debouncedQuery: String = ""
    @Published var isTyping: Bool = false

    private var cancellables = Set<AnyCancellable>()

    init() {
        $query
            .debounce(for: .seconds(0.2), scheduler: DispatchQueue.main)
            .sink { [weak self] value in
                self?.isTyping = true
                self?.debouncedQuery = value
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    self?.isTyping = false
                }
            }
            .store(in: &cancellables)
    }
}

struct AppReplaceOption : Hashable {
    var isReplace: Bool
    var nameOfFolderToInstall: String
    var appToReplace: LCAppModel?
}

struct LCAppListView : View, LCAppBannerDelegate, LCAppModelDelegate {
    @State var didAppear = false
    // ipa choosing stuff
    @State var choosingIPA = false
    @State var errorShow = false
    @State var errorInfo = ""
    
    // ipa installing stuff
    @State var installprogressVisible = false
    @State var installProgressPercentage : Float = 0.0
    @State var installObserver : NSKeyValueObservation?
    
    @State var installOptions: [AppReplaceOption]
    @StateObject var installReplaceAlert = AlertHelper<AppReplaceOption>()
    
    @State var webViewOpened = false
    @State var webViewURL : URL = URL(string: "about:blank")!
    @StateObject private var webViewUrlInput = InputHelper()
    
    @EnvironmentObject var downloadHelper: DownloadHelper
    @StateObject private var installUrlInput = InputHelper()
    
    @State private var jitLog = ""
    @StateObject private var jitAlert = YesNoHelper()
    
    @StateObject private var runWhenMultitaskAlert = YesNoHelper()
    
    @StateObject private var generatedIconStyleSelector = AlertHelper<GeneratedIconStyle>()
    
    @State var safariViewOpened = false
    @State var safariViewURL = URL(string: "https://google.com")!
    
    @State private var navigateTo : AnyView?
    @State private var isNavigationActive = false
    
    @State private var helpPresent = false
    
    @State private var customSortViewPresent = false
    @State private var showGuestApps = false

    // Keep the upstream Apps tab and delegate lifecycle, but present accounts first.
    private var switchGOApps: [LCAppModel] {
        sortedApps.filter { app in
            !app.uiIsHidden && !app.uiIsLocked && !app.appInfo.isLocked && !app.appInfo.isHidden &&
            (app.bundleIdentifier.localizedCaseInsensitiveContains("pokemongo") ||
             app.displayName.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .localizedCaseInsensitiveContains("pokemon go"))
        }
    }
    private var showingAccounts: Bool {
        !showGuestApps && !switchGOApps.isEmpty
    }
    
    @EnvironmentObject private var sharedModel : SharedModel
    @EnvironmentObject private var sharedAppSortManager : LCAppSortManager
    
    @AppStorage("LCMultitaskMode", store: LCUtils.appGroupUserDefault) var multitaskMode: MultitaskMode = .virtualWindow
    @AppStorage("darkModeIcon", store: LCUtils.appGroupUserDefault) private var darkModeIcon = false
    
    @State private var isViewAppeared = false
    
    @ObservedObject var searchContext: SearchContext = SearchContext()
    var sortedApps: [LCAppModel] {
        return sharedAppSortManager.sortedApps
    }
    
    var sortedHiddenApps: [LCAppModel] {
        return sharedAppSortManager.sortedHiddenApps
    }
    
    var filteredApps: [LCAppModel] {
        let apps = sortedApps
        if searchContext.debouncedQuery.isEmpty {
            return apps
        } else {
            return apps.filter { app in
                app.appInfo.displayName().localizedCaseInsensitiveContains(searchContext.debouncedQuery) ||
                app.appInfo.bundleIdentifier()!.localizedCaseInsensitiveContains(searchContext.debouncedQuery)
            }
        }
    }
    
    var filteredHiddenApps: [LCAppModel] {
        let apps = sortedHiddenApps
        if searchContext.debouncedQuery.isEmpty || !sharedModel.isHiddenAppUnlocked {
            return apps
        } else {
            return apps.filter { app in
                app.appInfo.displayName().localizedCaseInsensitiveContains(searchContext.debouncedQuery) ||
                app.appInfo.bundleIdentifier()!.localizedCaseInsensitiveContains(searchContext.debouncedQuery)
            }
        }
    }
    
    init() {
        _installOptions = State(initialValue: [])
    }
    
    private var switchGOHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(showingAccounts ? "YOUR PROFILES" : "APP LIBRARY")
                        .font(.caption.weight(.semibold))
                        .tracking(1.4)
                        .foregroundStyle(.secondary)
                    Text(showingAccounts ? "Choose an account" : "Manage guest apps")
                        .font(.title2.weight(.bold))
                }
                Spacer()
                if !switchGOApps.isEmpty {
                    Button {
                        showGuestApps.toggle()
                    } label: {
                        Label(showingAccounts ? "Guest apps" : "Accounts",
                              systemImage: showingAccounts ? "square.stack" : "person.2")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }
            }
            if showingAccounts {
                ForEach(switchGOApps, id: \.self) { app in
                    GOSwitchProfilesView(model: app)
                }
            } else {
                if switchGOApps.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Welcome to switchGO", systemImage: "arrow.left.arrow.right")
                            .font(.headline)
                        Text("Import your game using the plus button. Your unlocked profiles will appear here automatically.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                }
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search guest apps", text: $searchContext.query)
                }
                .padding(12)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var guestAppLibrary: some View {
        if !showingAccounts {
            LazyVStack {
                ForEach(filteredApps, id: \.self) { app in
                    LCAppBanner(appModel: app, delegate: self)
                }
                .transition(.scale)
            }
            .padding()
            .animation(searchContext.isTyping ? nil : .easeInOut, value: filteredApps)

            VStack {
                if LCUtils.appGroupUserDefault.bool(forKey: "LCStrictHiding") {
                    if sharedModel.isHiddenAppUnlocked {
                        LazyVStack {
                            HStack {
                                Text("lc.appList.hiddenApps".loc)
                                    .font(.system(.title2).bold())
                                Spacer()
                            }
                            
                            ForEach(filteredHiddenApps, id: \.self) { app in
                                LCAppBanner(appModel: app, delegate: self)
                            }
                            .transition(.scale)
                            
                        }
                        .padding()
                        .transition(.opacity)
                        .animation(searchContext.isTyping ? nil : .easeInOut, value: filteredHiddenApps)
                        
                        if sharedModel.hiddenApps.count == 0 {
                            Text("lc.appList.hideAppTip".loc)
                                .foregroundStyle(.gray)
                        }
                    }
                } else if sharedModel.hiddenApps.count > 0 {
                    LazyVStack {
                        HStack {
                            Text("lc.appList.hiddenApps".loc)
                                .font(.system(.title2).bold())
                            Spacer()
                        }
                        ForEach(filteredHiddenApps, id: \.self) { app in
                            if sharedModel.isHiddenAppUnlocked {
                                LCAppBanner(appModel: app, delegate: self)
                            } else {
                                LCAppSkeletonBanner()
                            }
                        }
                        .animation(.easeInOut, value: sharedModel.isHiddenAppUnlocked)
                        .onTapGesture {
                            Task { await authenticateUser() }
                        }
                    }
                    .padding()
                    .animation(searchContext.isTyping ? nil : .easeInOut, value: filteredHiddenApps)
                }

                let appCount = sharedModel.isHiddenAppUnlocked ? filteredApps.count + filteredHiddenApps.count : filteredApps.count
                Text(appCount > 0 || searchContext.debouncedQuery != "" ? "lc.appList.appCounter %lld".localizeWithFormat(appCount) : (sharedModel.multiLCStatus == 2 ? "lc.appList.convertToSharedToShowInLC2".loc : "lc.appList.installTip".loc))
                    .padding(.horizontal)
                    .foregroundStyle(.gray)
                    .animation(searchContext.isTyping ? nil : .easeInOut, value: appCount)
                    .onTapGesture(count: 3) {
                        Task { await authenticateUser() }
                    }
            }.animation(searchContext.isTyping ? nil : .easeInOut, value: LCUtils.appGroupUserDefault.bool(forKey: "LCStrictHiding"))

            if sharedModel.multiLCStatus == 2 {
                Text("lc.appList.manageInPrimaryTip".loc).foregroundStyle(.gray).padding()
            }

        }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                NavigationLink(
                    destination: navigateTo,
                    isActive: $isNavigationActive,
                    label: {
                        EmptyView()
                })
                .hidden()
                
                switchGOHeader
                guestAppLibrary

            }
            .navigationBarProgressBar(show:$installprogressVisible, progress: $installProgressPercentage)
            .coordinateSpace(name: "scroll")
            .onAppear {
                if !didAppear {
                    onAppear()
                }
            }
            
            .navigationTitle("switchGO")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if sharedModel.multiLCStatus != 2 {
                        if !installprogressVisible {
                            Menu {
                                
                                Button("lc.appList.installFromIpa".loc, systemImage: "doc.badge.plus", action: {
                                    choosingIPA = true
                                })
                                Button("lc.appList.installFromUrl".loc, systemImage: "link.badge.plus", action: {
                                    Task{ await startInstallFromUrl() }
                                })
                            } label: {
                                Label("add", systemImage: "plus")
                            }
                            
                        } else {
                            ProgressView().progressViewStyle(.circular).padding(.horizontal, 8)
                        }
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    if(UserDefaults.sideStoreExist()) {
                        Button {
                            LCUtils.openSideStore(delegate: self)
                        } label: {
                            IconImageView(icon: BuiltInSideStoreAppInfo.shared.iconIsDarkIcon(darkModeIcon))
                                .frame(width: UIFont.preferredFont(forTextStyle: .body).lineHeight, height: UIFont.preferredFont(forTextStyle: .body).lineHeight)

                        }
                    } else {
                        Button("Help", systemImage: "questionmark") {
                            helpPresent = true
                        }
                    }
                    

                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    Button("lc.appList.openLink".loc, systemImage: "link", action: {
                        Task { await onOpenWebViewTapped() }
                    })
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort by", selection: $sharedAppSortManager.appSortType) {
                            ForEach(AppSortType.allCases, id: \.self) { sortType in
                                Label(sortType.displayName, systemImage: sortType.systemImage)
                                    .tag(sortType)
                            }
                        }
                        .onChange(of: sharedAppSortManager.appSortType) { newValue in
                            if sharedAppSortManager.appSortType == .custom {
                                customSortViewPresent = true
                            }
                        }
                        if sharedAppSortManager.appSortType == .custom {
                            Divider()
                            
                            Button {
                                customSortViewPresent = true
                            } label: {
                                Label("lc.appList.sort.customManage".loc, systemImage: "slider.horizontal.3")
                            }
                        }
                    } label: {
                        Label("Sort by", systemImage: "line.3.horizontal.decrease.circle")
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .alert("lc.common.error".loc, isPresented: $errorShow){
            Button("lc.common.ok".loc, action: {
            })
            Button("lc.common.copy".loc, action: {
                copyError()
            })
        } message: {
            Text(errorInfo)
        }
        .betterFileImporter(isPresented: $choosingIPA, types: [.ipa, .tipa], multiple: false, callback: { fileUrls in
            Task { await startInstallApp(fileUrls[0]) }
        }, onDismiss: {
            choosingIPA = false
        })
        .alert("lc.appList.installation".loc, isPresented: $installReplaceAlert.show) {
            ForEach(installOptions, id: \.self) { installOption in
                Button(role: installOption.isReplace ? .destructive : nil, action: {
                    installReplaceAlert.close(result: installOption)
                }, label: {
                    Text(installOption.isReplace ? installOption.nameOfFolderToInstall : "lc.appList.installAsNew".loc)
                })
            
            }
            Button(role: .cancel, action: {
                installReplaceAlert.close(result: nil)
            }, label: {
                Text("lc.appList.abortInstallation".loc)
            })
        } message: {
            Text("lc.appList.installReplaceTip".loc)
        }
        .alert("lc.webView.runApp".loc, isPresented: $runWhenMultitaskAlert.show) {
            Button(role: .destructive) {
                runWhenMultitaskAlert.close(result: true)
            } label: {
                Text("lc.common.continue".loc)
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                runWhenMultitaskAlert.close(result: false)
            }
        } message: {
            Text("lc.appBanner.confirmRunWhenMultitasking".loc)
        }
        .alert("lc.appList.generatedIconStyleSelector.title".loc, isPresented:$generatedIconStyleSelector.show) {
            Button {
                generatedIconStyleSelector.close(result: .Light)
            } label: {
                Text("lc.appList.generatedIconStyleSelector.light".loc)
            }
            Button {
                generatedIconStyleSelector.close(result: .Dark)
            } label: {
                Text("lc.appList.generatedIconStyleSelector.dark".loc)
            }
            Button {
                generatedIconStyleSelector.close(result: .Original)
            } label: {
                Text("lc.appList.generatedIconStyleSelector.original".loc)
            }
            Button("lc.common.cancel".loc, role: .cancel) {
                generatedIconStyleSelector.close(result: nil)
            }
        }
        .textFieldAlert(
            isPresented: $webViewUrlInput.show,
            title:  "lc.appList.enterUrlTip".loc,
            text: $webViewUrlInput.initVal,
            placeholder: "scheme://",
            action: { newText in
                webViewUrlInput.close(result: newText)
            },
            actionCancel: {_ in
                webViewUrlInput.close(result: nil)
            }
        )
        .textFieldAlert(
            isPresented: $installUrlInput.show,
            title:  "lc.appList.installUrlInputTip".loc,
            text: $installUrlInput.initVal,
            placeholder: "https://",
            action: { newText in
                installUrlInput.close(result: newText)
            },
            actionCancel: {_ in
                installUrlInput.close(result: nil)
            }
        )
        .sheet(isPresented: $jitAlert.show, onDismiss: {
            jitAlert.close(result: false)
        }) {
            JITEnablingModal
        }
        .onChange(of: jitAlert.show) { newValue in
            sharedModel.isJITModalOpen = newValue
        }
        .fullScreenCover(isPresented: $webViewOpened) {
            LCWebView(url: $webViewURL, isPresent: $webViewOpened, itmsServicesHandler: { urlStr in
                await installFromPlist(urlStr: urlStr)
            })
        }
        .fullScreenCover(isPresented: $safariViewOpened) {
            SafariView(url: $safariViewURL)
        }
        .sheet(isPresented: $helpPresent) {
            LCHelpView(isPresent: $helpPresent)
        }
        .sheet(isPresented: $customSortViewPresent) {
            LCCustomSortView()
        }
        .onAppear() {
            if !isViewAppeared {
                if let webpageUrlStr = UserDefaults.standard.string(forKey: "webPageToOpen") {
                    Task { await openWebView(urlString: webpageUrlStr) }
                    UserDefaults.standard.set(nil, forKey: "webPageToOpen")
                }
                
                guard sharedModel.selectedTab == .apps, let link = sharedModel.deepLink else { return }
                sharedModel.deepLink = nil
                handleURL(url: link)
                isViewAppeared = true
            }
        }
        .onChange(of: sharedModel.deepLink) { link in
            guard sharedModel.selectedTab == .apps, let link else { return }
            sharedModel.deepLink = nil
            handleURL(url: link)
        }
        .onDrop(of: [.url], isTargeted: nil) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, error in
                guard let url else { return }
                Task {
                    guard let urlToOpen = await webViewUrlInput.open(initVal: url.absoluteString), urlToOpen != "" else {
                        return
                    }
                    await openWebView(urlString: urlToOpen)
                }
            }
            return true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.InstallAppNotification)) { obj in
            if let obj2 = obj.object as? [String: Any], let installUrl = obj2["url"] as? URL {
                Task { await installFromUrl(urlStr: installUrl.absoluteString) }
            }
        }
        // Account and guest app searches are separate, inline fields.

    }
    
    var JITEnablingModal : some View {
        NavigationView {
            ScrollViewReader { proxy in
                ScrollView {
                    Text("lc.appBanner.waitForJitMsg".loc)
                        .padding(.vertical)
                        .id(0)
                    
                    HStack {
                        Text(jitLog)
                            .font(.system(size: 12).monospaced())
                            .fixedSize(horizontal: false, vertical: false)
                            .textSelection(.enabled)
                        Spacer()
                    }
                    
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal)
                .onAppear {
                    proxy.scrollTo(0)
                }
            }
            .navigationTitle("lc.appBanner.waitForJitTitle".loc)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("lc.common.cancel".loc, role: .cancel) {
                        jitAlert.close(result: false)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        jitAlert.close(result: true)
                    } label: {
                        Text("lc.appBanner.jitLaunchNow".loc)
                    }
                }
            }
        }
    }
    
    func onOpenWebViewTapped() async {
        guard let urlToOpen = await webViewUrlInput.open(), urlToOpen != "" else {
            return
        }
        await openWebView(urlString: urlToOpen)
        
    }
    func onAppear() {
        for app in sharedModel.apps {
            app.delegate = self
        }
        for app in sharedModel.hiddenApps {
            app.delegate = self
        }
        didAppear = true
    }
    
    
    func openWebView(urlString: String) async {
        guard var urlToOpen = URLComponents(string: urlString), urlToOpen.url != nil else {
            errorInfo = "lc.appList.urlInvalidError".loc
            errorShow = true
            return
        }
        if urlToOpen.scheme == nil || urlToOpen.scheme! == "" {
            urlToOpen.scheme = "https"
        }
        
        if urlToOpen.scheme?.lowercased() == "itms-services" {
            await installFromPlist(urlStr: urlString)
            return
        }
        
        if urlToOpen.scheme != "https" && urlToOpen.scheme != "http" {
            var appToLaunch : LCAppModel? = nil
            var appListsToConsider = [sharedModel.apps]
            if sharedModel.isHiddenAppUnlocked || !LCUtils.appGroupUserDefault.bool(forKey: "LCStrictHiding") {
                appListsToConsider.append(sharedModel.hiddenApps)
            }
            appLoop:
            for appList in appListsToConsider {
                for app in appList {
                    if let schemes = app.appInfo.urlSchemes() {
                        for scheme in schemes {
                            if let scheme = scheme as? String, scheme == urlToOpen.scheme {
                                appToLaunch = app
                                break appLoop
                            }
                        }
                    }
                }
            }


            guard let appToLaunch = appToLaunch else {
                errorInfo = "lc.appList.schemeCannotOpenError %@".localizeWithFormat(urlToOpen.scheme!)
                errorShow = true
                return
            }
            
            if appToLaunch.appInfo.isLocked && !sharedModel.isHiddenAppUnlocked {
                do {
                    if !(try await LCUtils.authenticateUser()) {
                        return
                    }
                } catch {
                    errorInfo = error.localizedDescription
                    errorShow = true
                    return
                }
            }
            
            do {
                try await appToLaunch.runApp(urlStr: urlToOpen.url!.absoluteString)
            } catch {
                errorInfo = error.localizedDescription
                errorShow = true
            }
            
            return
        }
        webViewURL = urlToOpen.url!
        if webViewOpened {
            webViewOpened = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: {
                webViewOpened = true
            })
        } else {
            webViewOpened = true
        }
    }


    
    func startInstallApp(_ fileUrl:URL) async {
        do {
            self.installprogressVisible = true
            try await installIpaFile(fileUrl)
            try FileManager.default.removeItem(at: fileUrl)
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
            self.installprogressVisible = false
        }
    }
    
    nonisolated func decompress(_ path: String, _ destination: String ,_ progress: Progress) async -> Int32 {
        extract(path, destination, progress)
    }
    
    func installIpaFile(_ url:URL) async throws {
        let fm = FileManager()
        
        let installProgress = Progress.discreteProgress(totalUnitCount: 100)
        self.installProgressPercentage = 0.0
        self.installObserver = installProgress.observe(\.fractionCompleted) { p, v in
            DispatchQueue.main.async {
                self.installProgressPercentage = Float(p.fractionCompleted)
            }
        }
        let decompressProgress = Progress.discreteProgress(totalUnitCount: 100)
        installProgress.addChild(decompressProgress, withPendingUnitCount: 80)
        let payloadPath = fm.temporaryDirectory.appendingPathComponent("Payload")
        if fm.fileExists(atPath: payloadPath.path) {
            try fm.removeItem(at: payloadPath)
        }
        
        // decompress
        guard await decompress(url.path, fm.temporaryDirectory.path, decompressProgress) == 0 else {
            throw "lc.appList.urlFileIsNotIpaError".loc
        }

        let payloadContents = try fm.contentsOfDirectory(atPath: payloadPath.path)
        var appBundleName : String? = nil
        for fileName in payloadContents {
            if fileName.hasSuffix(".app") {
                appBundleName = fileName
                break
            }
        }
        guard let appBundleName = appBundleName else {
            throw "lc.appList.bundleNotFondError".loc
        }

        let appFolderPath = payloadPath.appendingPathComponent(appBundleName)
        
        guard let newAppInfo = LCAppInfo(bundlePath: appFolderPath.path) else {
            throw "lc.appList.infoPlistCannotReadError".loc
        }

        var appRelativePath = "\(newAppInfo.bundleIdentifier()!.sanitizeNonACSII()).app"
        var outputFolder = LCPath.bundlePath.appendingPathComponent(appRelativePath)
        var appToReplace : LCAppModel? = nil
        // Folder exist! show alert for user to choose which bundle to replace
        var sameBundleIdApp = sharedModel.apps.filter { app in
            return app.appInfo.bundleIdentifier()! == newAppInfo.bundleIdentifier()
        }
        if sameBundleIdApp.count == 0 {
            sameBundleIdApp = sharedModel.hiddenApps.filter { app in
                return app.appInfo.bundleIdentifier()! == newAppInfo.bundleIdentifier()
            }
            
            // we found a hidden app, we need to authenticate before proceeding
            if sameBundleIdApp.count > 0 && !sharedModel.isHiddenAppUnlocked {
                do {
                    if !(try await LCUtils.authenticateUser()) {
                        self.installprogressVisible = false
                        return
                    }
                } catch {
                    errorInfo = error.localizedDescription
                    errorShow = true
                    self.installprogressVisible = false
                    return
                }
            }
            
        }
        
        if fm.fileExists(atPath: outputFolder.path) || sameBundleIdApp.count > 0 {
            appRelativePath = "\(newAppInfo.bundleIdentifier()!)_\(Int(CFAbsoluteTimeGetCurrent())).app"
            
            self.installOptions = [AppReplaceOption(isReplace: false, nameOfFolderToInstall: appRelativePath)]
            
            for app in sameBundleIdApp {
                self.installOptions.append(AppReplaceOption(isReplace: true, nameOfFolderToInstall: app.appInfo.relativeBundlePath, appToReplace: app))
            }

            guard let installOptionChosen = await installReplaceAlert.open() else {
                // user cancelled
                self.installprogressVisible = false
                try fm.removeItem(at: payloadPath)
                return
            }
            
            if let appToReplace = installOptionChosen.appToReplace, appToReplace.uiIsShared {
                outputFolder = LCPath.lcGroupBundlePath.appendingPathComponent(installOptionChosen.nameOfFolderToInstall)
            } else {
                outputFolder = LCPath.bundlePath.appendingPathComponent(installOptionChosen.nameOfFolderToInstall)
            }
            appRelativePath = installOptionChosen.nameOfFolderToInstall
            appToReplace = installOptionChosen.appToReplace
            if installOptionChosen.isReplace {
                try fm.removeItem(at: outputFolder)
            }
        }
        // Move it!
        try fm.moveItem(at: appFolderPath, to: outputFolder)
        let finalNewApp = LCAppInfo(bundlePath: outputFolder.path)
        finalNewApp?.relativeBundlePath = appRelativePath
        
        guard let finalNewApp else {
            errorInfo = "lc.appList.appInfoInitError".loc
            errorShow = true
            return
        }
        
        // patch and sign it
        var signError : String? = nil
        var signSuccess = false
        await withUnsafeContinuation({ c in
            if appToReplace?.uiDontSign ?? false || LCUtils.appGroupUserDefault.bool(forKey: "LCDontSignApp") {
                finalNewApp.dontSign = true
            }
            finalNewApp.patchExecAndSignIfNeed(completionHandler: { success, error in
                signError = error
                signSuccess = success
                c.resume()
            }, progressHandler: { signProgress in
                installProgress.addChild(signProgress!, withPendingUnitCount: 20)
            }, forceSign: false)
        })
        
        // we leave it unsigned even if signing failed
        if let signError {
            if signSuccess {
                errorInfo = "\("lc.appList.signSuccessWithError".loc)\n\n\(signError)"
            } else {
                errorInfo = signError.loc
            }
            errorShow = true
        }
        
        if let appToReplace {
            LCAppModel.copy(fromApp: appToReplace, toAppInfo: finalNewApp)
        } else {
            // enable SDK version spoof by defalut
            finalNewApp.spoofSDKVersion = true
        }
        finalNewApp.installationDate = Date.now
        
        DispatchQueue.main.async {
            if let appToReplace {
                let newAppModel = LCAppModel(appInfo: finalNewApp, delegate: self)
                
                if appToReplace.uiIsHidden {
                    sharedModel.hiddenApps.removeAll { $0 == appToReplace }
                    sharedModel.hiddenApps.append(newAppModel)
                } else {
                    sharedModel.apps.removeAll { $0 == appToReplace }
                    sharedModel.apps.append(newAppModel)
                }

            } else {
                let newAppModel = LCAppModel(appInfo: finalNewApp, delegate: self)
                sharedModel.apps.append(newAppModel)
                
                // add url schemes
                if let urlSchemes = finalNewApp.urlSchemes(), urlSchemes.count > 0 {
                    UserDefaults.lcShared().mutableArrayValue(forKey: "LCGuestURLSchemes")
                        .addObjects(from: urlSchemes as! [Any])
                }
            }

            self.installprogressVisible = false
        }
    }
    
    func startInstallFromUrl() async {
        guard let installUrlStr = await installUrlInput.open(), installUrlStr.count > 0 else {
            return
        }
        if let url = URL(string:installUrlStr), url.scheme?.lowercased() == "itms-services" {
            await installFromPlist(urlStr: installUrlStr)
            return
        }
        await installFromUrl(urlStr: installUrlStr)
    }
    
    func installFromPlist(urlStr: String) async {
        if self.installprogressVisible {
            return
        }
        
        if sharedModel.multiLCStatus == 2 {
            errorInfo = "lc.appList.manageInPrimaryTip".loc
            errorShow = true
            return
        }
        
        var plistUrlStr = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if plistUrlStr.lowercased().hasPrefix("itms-services://") {
            if let urlComponents = URLComponents(string: plistUrlStr),
               let queryItems = urlComponents.queryItems,
               let urlParam = queryItems.first(where: { $0.name == "url" })?.value {
                plistUrlStr = urlParam
            } else {
                errorInfo = "lc.appList.plistInvalidError".loc
                errorShow = true
                return
            }
        }
        
        guard let plistUrl = URL(string: plistUrlStr) else {
            errorInfo = "lc.appList.urlInvalidError".loc
            errorShow = true
            return
        }
        
        do {
            let (data, _) = try await URLSession.shared.data(from: plistUrl)
            
            guard let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                  let items = plist["items"] as? [[String: Any]],
                  let firstItem = items.first,
                  let assets = firstItem["assets"] as? [[String: Any]] else {
                errorInfo = "lc.appList.plistParseError".loc
                errorShow = true
                return
            }
            
            var ipaUrlStr: String?
            for asset in assets {
                if let kind = asset["kind"] as? String, kind == "software-package",
                   let url = asset["url"] as? String {
                    ipaUrlStr = url
                    break
                }
            }
            
            guard let ipaUrlStr else {
                errorInfo = "lc.appList.plistNoIpaError".loc
                errorShow = true
                return
            }
            
            await installFromUrl(urlStr: ipaUrlStr)
            
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
    }
    
    func installFromUrl(urlStr: String) async {
        // ignore any install request if we are installing another app
        if self.installprogressVisible {
            return
        }
        
        if sharedModel.multiLCStatus == 2 {
            errorInfo = "lc.appList.manageInPrimaryTip".loc
            errorShow = true
            return
        }
        
        guard var installUrl = URL(string: urlStr) else {
            errorInfo = "lc.appList.urlInvalidError".loc
            errorShow = true
            return
        }
        
        self.installprogressVisible = true
        defer {
            self.installprogressVisible = false
        }
        
        if installUrl.isFileURL {
            // install from local, we directly call local install method
            let fileExtension = installUrl.pathExtension.lowercased()
            if fileExtension != "ipa" && fileExtension != "tipa" {
                errorInfo = "lc.appList.urlFileIsNotIpaError".loc
                errorShow = true
                return
            }
            
            let fm = FileManager.default
            var didStartAccessing = false
            if !fm.isReadableFile(atPath: installUrl.path),
               let bookmarkData = LCUtils.appGroupUserDefault.data(forKey: "LCLaunchExtensionFileBookmark") {
                do {
                    var isStale = false
                    let resolvedURL = try URL(
                        resolvingBookmarkData: bookmarkData,
                        options: URL.BookmarkResolutionOptions(rawValue: 1 << 10),
                        relativeTo: nil,
                        bookmarkDataIsStale: &isStale
                    )
                    installUrl = resolvedURL
                    didStartAccessing = resolvedURL.startAccessingSecurityScopedResource()
                } catch {
                    errorInfo =  "Failed to resolve shared IPA bookmark: \(error.localizedDescription)"
                    errorShow = true
                    return
                }
            }

            if !fm.isReadableFile(atPath: installUrl.path) && !didStartAccessing {
                didStartAccessing = installUrl.startAccessingSecurityScopedResource()
            }

            if !fm.isReadableFile(atPath: installUrl.path) && !didStartAccessing {
                errorInfo = "lc.appList.ipaAccessError".loc
                errorShow = true
                return
            }
            
            defer {
                if didStartAccessing {
                    installUrl.stopAccessingSecurityScopedResource()
                }
            }
            
            do {
                try await installIpaFile(installUrl)
            } catch {
                errorInfo = error.localizedDescription
                errorShow = true
            }
            
            do {
                // delete ipa if it's in inbox
                var shouldDelete = false
                if let documentsDirectory = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
                    let inboxURL = documentsDirectory.appendingPathComponent("Inbox")
                    shouldDelete = installUrl.deletingLastPathComponent().standardizedFileURL == inboxURL.standardizedFileURL
                }
                if shouldDelete {
                    try fm.removeItem(at: installUrl)
                }
            } catch {
                errorInfo = error.localizedDescription
                errorShow = true
            }
            return
        }
        
        do {
            let fileManager = FileManager.default
            let destinationURL = fileManager.temporaryDirectory.appendingPathComponent(installUrl.lastPathComponent)
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            
            try await downloadHelper.download(url: installUrl, to: destinationURL)
            if downloadHelper.cancelled {
                return
            }
            try await installIpaFile(destinationURL)
            try fileManager.removeItem(at: destinationURL)
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
        
    }
    
    func removeApp(app: LCAppModel) {
        DispatchQueue.main.async {
            sharedModel.apps.removeAll { now in
                return app == now
            }
            sharedModel.hiddenApps.removeAll { now in
                return app == now
            }
            
        }
    }
    
    func changeAppVisibility(app: LCAppModel) {
        DispatchQueue.main.async {
            if app.appInfo.isHidden {
                sharedModel.apps.removeAll { now in
                    return app == now
                }
                if !sharedModel.hiddenApps.contains(app) {
                    sharedModel.hiddenApps.append(app)
                }
                UserDefaults.lcShared().mutableArrayValue(forKey: "LCGuestURLSchemes")
                    .removeObjects(in: app.appInfo.urlSchemes() as! [Any])
            } else {
                sharedModel.hiddenApps.removeAll { now in
                    return app == now
                }
                if !sharedModel.apps.contains(app) {
                    sharedModel.apps.append(app)
                }
                UserDefaults.lcShared().mutableArrayValue(forKey: "LCGuestURLSchemes")
                    .addObjects(from: app.appInfo.urlSchemes() as! [Any])
            }
            
        }
    }
    
    func launchAppWithBundleId(bundleId : String, container : String?, urlStr: String? = nil, forceJIT: Bool? = nil) async {
        if bundleId == "" {
            return
        }
        var appFound : LCAppModel? = nil
        var isFoundAppLocked = false
        for app in sharedModel.apps {
            if app.appInfo.relativeBundlePath == bundleId {
                appFound = app
                if app.appInfo.isLocked {
                    isFoundAppLocked = true
                }
                break
            }
        }
        if appFound == nil && !LCUtils.appGroupUserDefault.bool(forKey: "LCStrictHiding") {
            for app in sharedModel.hiddenApps {
                if app.appInfo.relativeBundlePath == bundleId {
                    appFound = app
                    isFoundAppLocked = true
                    break
                }
            }
        }
        
        if appFound == nil && bundleId == "builtinSideStore" {
            appFound = LCAppModel(appInfo: BuiltInSideStoreAppInfo.shared)
        }
        
        if isFoundAppLocked && !sharedModel.isHiddenAppUnlocked {
            do {
                let result = try await LCUtils.authenticateUser()
                if !result {
                    return
                }
            } catch {
                errorInfo = error.localizedDescription
                errorShow = true
                return
            }
        }
        
        guard let appFound else {
            errorInfo = "lc.appList.appNotFoundError".loc
            errorShow = true
            return
        }

        do {
            try await appFound.runApp(multitask: nil, containerFolderName: container, urlStr: urlStr, forceJIT: forceJIT)
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
        }
        
    }
    
    func authenticateUser() async {
        do {
            if !(try await LCUtils.authenticateUser()) {
                return
            }
        } catch {
            errorInfo = error.localizedDescription
            errorShow = true
            return
        }
    }
    
    func jitLaunch(appName: String, classicMode: UInt) async {
        await jitLaunch(withScript: "", appName: appName, classicMode: classicMode)
    }

    func jitLaunch(withScript script: String, appName: String, classicMode: UInt) async {
        await MainActor.run {
            jitLog = ""
        }
        let enableJITTask = Task {
            
            let _ = await LCUtils.askForJIT(withScript: script, appName: appName, classicMode: classicMode) { newMsg in
                Task { await MainActor.run {
                    self.jitLog += "\(newMsg)\n"
                }}
            }
            guard let _ = JITEnablerType(rawValue: LCUtils.appGroupUserDefault.integer(forKey: "LCJITEnablerType")) else {
                return
            }
        }
        guard let result = await jitAlert.open(), result else {
            UserDefaults.standard.removeObject(forKey: "selected")
            enableJITTask.cancel()
            return
        }
        LCSharedUtils.launchToGuestApp(withClassicMode: classicMode)

    }
    
    func jitLaunch(withPID pid: Int, withScript script: String? = nil, appName: String) async {
        await MainActor.run {
            let encodedData = script?.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
                
            
            if let jitEnabler = JITEnablerType(rawValue: LCUtils.appGroupUserDefault.integer(forKey: "LCJITEnablerType")) {
                if jitEnabler == .StosDebug || jitEnabler == .StosDebugLC {
                    let encoded = encodedData.map { "&script=\($0)" } ?? ""
                    if jitEnabler == .StosDebugLC {
                        if let app = sharedModel.apps.first(where: { app in
                            return app.appInfo.urlSchemes().contains("stosdebug") &&
                            (sharedModel.multiLCStatus != 2 || app.appInfo.isShared)
                        }) {
                            if var url = URL(string: "stosdebug://enableJIT?bundleId=\(Bundle.main.bundleIdentifier!)&appName=\(appName)&pid=\(pid)&relaunchApp=false& forcePID=true\(encoded)") {
                                Task { await openWebView(urlString: url.absoluteString) }
                            }
                        } else {
                            errorInfo = "StosDebug is not found. Please install it first and switch it to shared app."
                            errorShow = true
                            return
                        }
                    } else {
                        if var url = URL(string: "stosdebug://enableJIT?bundleId=\(Bundle.main.bundleIdentifier!)&appName=\(appName)&pid=\(pid)&forcePID=true\(encoded)") {
                            UIApplication.shared.open(url)
                        }
                    }
                    return
                }
                
                let encoded = encodedData.map { "&script-data=\($0)" } ?? ""
                if let url = URL(string: "stikjit://enable-jit?bundle-id=\(Bundle.main.bundleIdentifier!)&pid=\(pid)\(encoded)") {
                    if jitEnabler == .StikJITLC {
                        if let app = sharedModel.apps.first(where: { app in
                            return app.appInfo.urlSchemes().contains("stikjit") &&
                            (sharedModel.multiLCStatus != 2 || app.appInfo.isShared)
                        }) {
                            Task { await openWebView(urlString: url.absoluteString) }
                        } else {
                            errorInfo = "StikDebug is not found. Please install it first and switch it to shared app."
                            errorShow = true
                            return
                        }
                    } else {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }
    }

    func showRunWhenMultitaskAlert() async -> Bool? {
        return await runWhenMultitaskAlert.open()
    }
    
    func installMdm(data: Data) {
        safariViewURL = URL(string:"data:application/x-apple-aspen-config;base64,\(data.base64EncodedString())")!
        safariViewOpened = true
    }
    
    func openNavigationView(view: AnyView) {
        navigateTo = view
        isNavigationActive = true
    }
    
    func promptForGeneratedIconStyle() async -> GeneratedIconStyle? {
        if #available(iOS 18.0, *) {
            return await generatedIconStyleSelector.open()
        } else {
            return .Light
        }
        
    }
    
    func closeNavigationView() {
        isNavigationActive = false
        navigateTo = nil
    }
    
    func copyError() {
        UIPasteboard.general.string = errorInfo
    }
    
    func handleURL(url : URL) {
        if url.isFileURL {
            Task { await installFromUrl(urlStr: url.absoluteString) }
            return
        }
        
        if url.scheme == "sidestore" && UserDefaults.sideStoreExist() {
            UserDefaults.standard.setValue(url.absoluteString, forKey: "launchAppUrlScheme")
            LCUtils.openSideStore(delegate: self)
            return
        }
        
        if url.host == "open-web-page" || url.host == "open-url" {
            if let urlComponent = URLComponents(url: url, resolvingAgainstBaseURL: false), let queryItem = urlComponent.queryItems?.first {
                if queryItem.value?.isEmpty ?? true {
                    return
                }
                
                if let decodedData = Data(base64Encoded: queryItem.value ?? ""),
                   let decodedUrl = String(data: decodedData, encoding: .utf8) {
                    Task { await openWebView(urlString: decodedUrl) }
                }
            }
        } else if url.host == "livecontainer-launch" {
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                var bundleId : String? = nil
                var containerName : String? = nil
                var forceJIT: Bool? = nil
                var urlStr: String? = nil
                for queryItem in components.queryItems ?? [] {
                    if queryItem.name == "bundle-name", let bundleId1 = queryItem.value {
                        bundleId = bundleId1
                    } else if queryItem.name == "container-folder-name", let containerName1 = queryItem.value {
                        containerName = containerName1
                    } else if queryItem.name == "jit", let forceJIT1 = queryItem.value {
                        if forceJIT1 == "true" {
                            forceJIT = true
                        } else if forceJIT1 == "false" {
                            forceJIT = false
                        }
                    } else if queryItem.name == "open-url" {
                        if let decodedData = Data(base64Encoded: queryItem.value ?? ""),
                           let decodedUrl = String(data: decodedData, encoding: .utf8) {
                            urlStr = decodedUrl
                        }
                    }
                }
                if let bundleId, bundleId != "ui"{
                    Task { await launchAppWithBundleId(bundleId: bundleId, container: containerName, urlStr: urlStr, forceJIT: forceJIT) }
                }
            }
        } else if url.host == "install" {
            if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                var installUrl : String? = nil
                for queryItem in components.queryItems ?? [] {
                    if queryItem.name == "url", let installUrl1 = queryItem.value {
                        installUrl = installUrl1
                    }
                }
                if let installUrl {
                    Task { await installFromUrl(urlStr: installUrl) }
                }
            }
        }
    }
    
}

extension View {
    func apply<V: View>(@ViewBuilder _ block: (Self) -> V) -> V { block(self) }
}


// GO Switch: a profile screen integrated into the LiveContainer host.
// All guest authentication continues through the guest application's normal UI.
private struct GOSwitchRecord: Codable, Equatable {
    var nickname = ""
    var folder = ""
    var provider = "Unknown"
    var team = "Unspecified"
    var trainerLevel = ""
    var notes = ""
    var symbol = "person.crop.circle.fill"
    var favorite = false
    var lastLaunch: Date?

    static let providers = ["Unknown", "PTC", "Google", "Apple", "Facebook", "Other"]
    static let teams = ["Unspecified", "Mystic", "Valor", "Instinct", "No team"]
    static let symbols = ["person.crop.circle.fill", "star.fill", "bolt.fill", "flame.fill",
                          "snowflake", "leaf.fill", "moon.stars.fill", "shield.fill", "sparkles"]
    func cleaned() -> GOSwitchRecord {
        var item = self
        item.nickname = String(nickname.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        item.folder = String(folder.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
        item.notes = String(notes.prefix(2000))
        item.trainerLevel = String(trainerLevel.filter { $0.isASCII && $0.isNumber }.prefix(3))
        if !Self.providers.contains(provider) { item.provider = "Unknown" }
        if !Self.teams.contains(team) { item.team = "Unspecified" }
        if !Self.symbols.contains(symbol) { item.symbol = Self.symbols[0] }
        return item
    }
}

private struct GOSwitchBackup: Codable {
    let schema: Int
    let guest: String
    let exportedAt: Date
    let profiles: [String: GOSwitchRecord]
}

private struct GOSwitchDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data = Data()
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let content = configuration.file.regularFileContents, content.count <= 2_000_000 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        data = content
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private final class GOSwitchLibrary: ObservableObject {
    @Published private(set) var records: [String: GOSwitchRecord] = [:]
    let scope: String
    private let storageKey: String

    init(scope: String) {
        self.scope = scope
        storageKey = "switchGO.metadata.v1." + scope
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([String: GOSwitchRecord].self, from: data) {
            records = decoded
        }
    }

    func record(for id: String) -> GOSwitchRecord {
        records[id] ?? GOSwitchRecord()
    }

    func save(_ record: GOSwitchRecord, id: String) {
        var next = records
        next[id] = record.cleaned()
        persist(next)
    }

    func merge(_ imported: [String: GOSwitchRecord], allowed: Set<String>) -> Int {
        var next = records
        var count = 0
        for (id, record) in imported where allowed.contains(id) {
            next[id] = record.cleaned()
            count += 1
        }
        persist(next)
        return count
    }

    private func persist(_ next: [String: GOSwitchRecord]) {
        guard let data = try? JSONEncoder().encode(next) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
        records = next
    }
}

private enum GOSwitchFilter: String, CaseIterable {
    case all = "All", favorites = "Favourites", recent = "Recent"
}

private enum GOSwitchTheme: String, CaseIterable {
    case mint = "Mint", ocean = "Ocean", violet = "Violet", ember = "Ember"
    var accent: Color {
        switch self {
        case .mint: return Color(red: 0.36, green: 0.93, blue: 0.73)
        case .ocean: return Color(red: 0.40, green: 0.73, blue: 1.0)
        case .violet: return Color(red: 0.77, green: 0.65, blue: 1.0)
        case .ember: return Color(red: 1.0, green: 0.68, blue: 0.38)
        }
    }
    var gradientEnd: Color {
        switch self {
        case .mint: return Color(red: 0.05, green: 0.26, blue: 0.23)
        case .ocean: return Color(red: 0.07, green: 0.20, blue: 0.38)
        case .violet: return Color(red: 0.23, green: 0.13, blue: 0.36)
        case .ember: return Color(red: 0.34, green: 0.16, blue: 0.09)
        }
    }
}

private struct GOSwitchEditorTarget: Identifiable {
    let id: String
    let originalName: String
    let record: GOSwitchRecord
}

private struct GOSwitchEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let target: GOSwitchEditorTarget
    let folders: [String]
    let onSave: (GOSwitchRecord) -> Void
    @State private var draft: GOSwitchRecord

    init(target: GOSwitchEditorTarget, folders: [String], onSave: @escaping (GOSwitchRecord) -> Void) {
        self.target = target
        self.folders = folders
        self.onSave = onSave
        _draft = State(initialValue: target.record)
    }

    var body: some View {
        NavigationView {
            Form {
                Section("Profile") {
                    TextField("Nickname", text: $draft.nickname)
                    Text("Original container: " + target.originalName)
                        .font(.caption).foregroundStyle(.secondary)
                    TextField("Folder / category", text: $draft.folder)
                    if !folders.isEmpty {
                        Menu("Choose existing folder") {
                            ForEach(folders, id: \.self) { folder in
                                Button(folder) { draft.folder = folder }
                            }
                            Button("No folder") { draft.folder = "" }
                        }
                    }
                    Toggle("Favourite", isOn: $draft.favorite)
                    Picker("Profile icon", selection: $draft.symbol) {
                        ForEach(GOSwitchRecord.symbols, id: \.self) { symbol in
                            Image(systemName: symbol).tag(symbol)
                        }
                    }
                }
                Section {
                    Picker("Login provider", selection: $draft.provider) {
                        ForEach(GOSwitchRecord.providers, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Trainer level", text: $draft.trainerLevel)
                        .keyboardType(.numberPad)
                    Picker("Team", selection: $draft.team) {
                        ForEach(GOSwitchRecord.teams, id: \.self) { Text($0).tag($0) }
                    }
                } header: {
                    Text("Trainer information")
                } footer: {
                    Text("Manually maintained. These fields are not read from the game.")
                }
                Section {
                    TextEditor(text: $draft.notes)
                        .frame(minHeight: 110)
                } header: {
                    Text("Notes")
                } footer: {
                    Text("Do not enter passwords or recovery codes. Notes are included in metadata backups.")
                }
            }
            .navigationTitle("Edit account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(draft.cleaned())
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

private struct GOSwitchAccountRow: View {
    let name: String
    let record: GOSwitchRecord
    let selected: Bool
    let accent: Color
    let disabled: Bool
    let onLaunch: () -> Void
    let onFavorite: () -> Void
    let onEdit: () -> Void

    private var subtitle: String {
        var parts: [String] = []
        if !record.trainerLevel.isEmpty { parts.append("Lv. " + record.trainerLevel) }
        if record.provider != "Unknown" { parts.append(record.provider) }
        if !record.folder.isEmpty { parts.append(record.folder) }
        if parts.isEmpty { parts.append(selected ? "Selected profile" : "Saved profile") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onEdit) {
                Image(systemName: record.symbol)
                    .font(.system(size: 26))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 42, height: 42)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit " + name)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.body.weight(.semibold)).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 4)
            Button(action: onFavorite) {
                Image(systemName: record.favorite ? "star.fill" : "star")
                    .foregroundStyle(record.favorite ? Color.orange : Color.secondary)
                    .frame(minWidth: 34, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(record.favorite ? "Remove favourite" : "Favourite")
            Button(action: onLaunch) {
                Image(systemName: "play.fill")
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 42, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(disabled)
            .accessibilityLabel("Launch " + name)
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .contextMenu {
            Button(action: onEdit) { Label("Edit account", systemImage: "pencil") }
            Button(action: onFavorite) { Label(record.favorite ? "Remove favourite" : "Favourite", systemImage: "star") }
        }
    }
}

private struct GOSwitchStorageRow: Identifiable {
    let id: String
    let name: String
    let bytes: Int64?
}

private struct GOSwitchProfilesView: View {
    @ObservedObject var model: LCAppModel
    @StateObject private var library: GOSwitchLibrary
    @EnvironmentObject private var sharedModel: SharedModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("switchGO.managerLock.v1") private var lockEnabled = false
    @AppStorage("switchGO.theme.v1") private var themeName = GOSwitchTheme.mint.rawValue
    @State private var unlocked = false
    @State private var authenticating = false
    @State private var query = ""
    @State private var filter = GOSwitchFilter.all
    @State private var folderFilter = ""
    @State private var newName = ""
    @State private var creating = false
    @State private var launching = false
    @State private var errorMessage = ""
    @State private var showError = false
    @State private var editing: GOSwitchEditorTarget?
    @State private var showTools = false
    @State private var exporting = false
    @State private var importing = false
    @State private var exportDocument = GOSwitchDocument()
    @State private var pendingBackup: GOSwitchBackup?
    @State private var confirmRestore = false
    @State private var storage: [GOSwitchStorageRow] = []
    @State private var calculatingStorage = false

    init(model: LCAppModel) {
        _model = ObservedObject(wrappedValue: model)
        let scope = (model.appInfo.relativeBundlePath ?? model.bundleIdentifier) + "|" + model.bundleIdentifier
        _library = StateObject(wrappedValue: GOSwitchLibrary(scope: scope))
    }

    private var theme: GOSwitchTheme { GOSwitchTheme(rawValue: themeName) ?? .mint }
    private var guestUnlocked: Bool {
        !model.uiIsLocked && !model.uiIsHidden && !model.appInfo.isLocked && !model.appInfo.isHidden
    }
    private var managerAvailable: Bool { guestUnlocked && (!lockEnabled || unlocked) }
    private func record(_ container: LCContainer) -> GOSwitchRecord {
        library.record(for: container.folderName)
    }
    private func displayName(_ container: LCContainer) -> String {
        let nickname = record(container).nickname
        return nickname.isEmpty ? container.name : nickname
    }
    private var folders: [String] {
        Array(Set(model.uiContainers.map { record($0).folder }.filter { !$0.isEmpty })).sorted()
    }
    private var favoritesCount: Int { model.uiContainers.filter { record($0).favorite }.count }
    private var lastUsed: LCContainer? {
        model.uiContainers.filter { record($0).lastLaunch != nil }.max {
            (record($0).lastLaunch ?? .distantPast) < (record($1).lastLaunch ?? .distantPast)
        }
    }
    private var visibleProfiles: [LCContainer] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = model.uiContainers.filter { container in
            let item = record(container)
            if filter == .favorites && !item.favorite { return false }
            if filter == .recent && item.lastLaunch == nil { return false }
            if !folderFilter.isEmpty && folders.contains(folderFilter) && item.folder != folderFilter { return false }
            return search.isEmpty || [displayName(container), container.name, item.folder, item.provider, item.team, item.notes]
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }
        return matching.sorted { a, b in
            let x = record(a), y = record(b)
            if filter == .recent {
                if x.lastLaunch != y.lastLaunch { return (x.lastLaunch ?? .distantPast) > (y.lastLaunch ?? .distantPast) }
            } else if x.favorite != y.favorite {
                return x.favorite
            }
            let comparison = displayName(a).localizedStandardCompare(displayName(b))
            return comparison == .orderedSame ? a.folderName < b.folderName : comparison == .orderedAscending
        }
    }
    private var canCreate: Bool {
        managerAvailable && !model.isAppRunning && !model.isSigningInProgress &&
        sharedModel.multiLCStatus != 2 && model.uiContainers.count < SharedModel.keychainAccessGroupCount
    }
    private func canLaunch(_ container: LCContainer) -> Bool {
        managerAvailable && !launching && !model.isAppRunning && !model.isSigningInProgress &&
        (container.storageBookMark == nil || container.resolvedContainerURL != nil)
    }

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("SWITCHGO / V0.3").font(.caption.weight(.bold)).tracking(2)
                        .foregroundStyle(theme.accent)
                    Text(model.displayName).font(.title3.weight(.semibold)).foregroundStyle(Color.white)
                }
                Spacer()
                Image(systemName: "arrow.left.arrow.right")
                    .font(.title.weight(.semibold)).foregroundStyle(theme.accent)
            }
            HStack(spacing: 20) {
                stat("Profiles", model.uiContainers.count)
                stat("Favourites", favoritesCount)
                stat("Folders", folders.count)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Color(red: 0.05, green: 0.10, blue: 0.15), theme.gradientEnd],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 24))
    }
    private func stat(_ title: String, _ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(String(count)).font(.system(.title2, design: .rounded).weight(.bold)).monospacedDigit()
                .foregroundStyle(Color.white)
            Text(title).font(.caption).foregroundStyle(Color.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder
    private var recentCard: some View {
        if let container = lastUsed, let date = record(container).lastLaunch {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("LAST LAUNCH REQUEST").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    Text(displayName(container)).font(.headline).lineLimit(1)
                    Text(date, style: .relative).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await launch(container) }
                } label: { Label("Open", systemImage: "play.fill") }
                .buttonStyle(.borderedProminent)
                .disabled(!canLaunch(container))
            }
            .padding(14)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        }
    }
    private var accountSearch: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search accounts", text: $query).autocorrectionDisabled(true)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Filter accounts", selection: $filter) {
                ForEach(GOSwitchFilter.allCases, id: \.self) { value in Text(value.rawValue).tag(value) }
            }
            .pickerStyle(.segmented)
            HStack {
                Menu {
                    Button("All folders") { folderFilter = "" }
                    ForEach(folders, id: \.self) { value in Button(value) { folderFilter = value } }
                } label: {
                    Label(folderFilter.isEmpty || !folders.contains(folderFilter) ? "All folders" : folderFilter,
                          systemImage: "folder")
                }
                Spacer()
                Text("\(visibleProfiles.count) shown").font(.caption).foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
    }
    private var accountToolbar: some View {
        HStack {
            Text("Accounts").font(.headline)
            Spacer()
            Button { showTools = true } label: { Image(systemName: "gearshape") }
                .buttonStyle(.bordered).accessibilityLabel("Account manager settings")
            Button { creating = true } label: { Label("Add", systemImage: "plus.circle.fill") }
                .buttonStyle(.borderedProminent).disabled(!canCreate || launching || creating)
        }
    }
    @ViewBuilder
    private var createAccountForm: some View {
        if creating {
            VStack(alignment: .leading, spacing: 10) {
                Text("New account").font(.headline)
                TextField("Account nickname", text: $newName)
                    .textFieldStyle(.roundedBorder).onSubmit { createProfile() }
                HStack {
                    Button("Cancel") { newName = ""; creating = false }.buttonStyle(.bordered)
                    Spacer()
                    Button("Create profile") {
                        createProfile()
                        filter = .all
                        folderFilter = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canCreate || launching || newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Text("Open the new profile and sign in normally.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        }
    }
    @ViewBuilder
    private var accountList: some View {
        if visibleProfiles.isEmpty {
            Text(model.uiContainers.isEmpty ? "Create your first account profile." : "No matching accounts.")
                .font(.subheadline).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center).padding(20)
        }
        LazyVStack(spacing: 8) {
            ForEach(visibleProfiles, id: \.folderName) { container in
                GOSwitchAccountRow(name: displayName(container), record: record(container),
                                   selected: model.uiSelectedContainer?.folderName == container.folderName,
                                   accent: theme.accent, disabled: !canLaunch(container),
                                   onLaunch: { Task { await launch(container) } },
                                   onFavorite: { toggleFavorite(container) },
                                   onEdit: { edit(container) })
            }
        }
    }
    private var managerContent: some View {
        VStack(alignment: .leading, spacing: 15) {
            dashboard
            recentCard
            accountSearch
            filters
            accountToolbar
            createAccountForm
            accountList
            if model.uiContainers.count >= SharedModel.keychainAccessGroupCount {
                Text("Profile capacity reached.").font(.footnote).foregroundStyle(.secondary)
            }
            Text("Tap an avatar or hold a row to edit. Trainer details are manual; the game controls when sign-in is required.")
                .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 16)
        }
    }
    private var lockedContent: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield").font(.system(size: 38)).foregroundStyle(Color.accentColor)
            Text("Account manager locked").font(.headline)
            Text("Unlock using Face ID, Touch ID or your device passcode.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { Task { await unlock() } } label: {
                Label("Unlock", systemImage: "faceid")
            }
            .buttonStyle(.borderedProminent).disabled(authenticating)
        }
        .frame(maxWidth: .infinity).padding(24)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
    }
    @ViewBuilder
    private var content: some View {
        if !guestUnlocked {
            Label("This guest is locked. Manage it in Guest apps.", systemImage: "lock.fill")
                .font(.subheadline).foregroundStyle(.secondary)
        } else if lockEnabled && !unlocked {
            lockedContent
        } else {
            managerContent
        }
    }

    var body: some View {
        content
            .sheet(item: $editing) { target in
                GOSwitchEditorView(target: target, folders: folders) { item in
                    if managerAvailable && model.uiContainers.contains(where: { $0.folderName == target.id }) {
                        library.save(item, id: target.id)
                    }
                }
            }
            .sheet(isPresented: $showTools) { toolsSheet }
            .alert("switchGO", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage) }
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .json,
                          defaultFilename: "switchGO-metadata") { result in
                if case .failure(let error) = result { fail(error.localizedDescription) }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                receiveBackup(result)
            }
            .confirmationDialog("Restore metadata?", isPresented: $confirmRestore, titleVisibility: .visible) {
                Button("Restore matching profiles") { restoreBackup() }
                Button("Cancel", role: .cancel) { pendingBackup = nil }
            } message: {
                Text("This replaces metadata for matching existing profiles only. No game data, login sessions or profiles will be created or removed.")
            }
            .onChange(of: scenePhase) { phase in
                if phase == .background && lockEnabled {
                    unlocked = false
                    editing = nil
                    showTools = false
                    pendingBackup = nil
                    confirmRestore = false
                    storage = []
                }
            }
    }

    private var toolsSheet: some View {
        NavigationView {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $themeName) {
                        ForEach(GOSwitchTheme.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                    }
                }
                Section {
                    Button {
                        Task { await changeLock() }
                    } label: {
                        Label(lockEnabled ? "Disable manager lock" : "Enable manager lock", systemImage: "faceid")
                    }
                    .disabled(authenticating)
                    if lockEnabled {
                        Button("Lock now") {
                            unlocked = false
                            showTools = false
                        }
                    }
                } header: { Text("Privacy") } footer: {
                    Text("Protects this manager screen only. Original LiveContainer guest controls and metadata files are not protected by this setting. Use the original guest lock for guest access.")
                }
                Section {
                    Button(calculatingStorage ? "Calculating…" : "Calculate profile storage") { calculateStorage() }
                        .disabled(calculatingStorage)
                    ForEach(storage) { row in
                        HStack {
                            Text(row.name).lineLimit(1)
                            Spacer()
                            Text(row.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "Unavailable")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if !storage.isEmpty {
                        Text("Measured total: " + ByteCountFormatter.string(fromByteCount: storage.compactMap { $0.bytes }.reduce(0, +), countStyle: .file))
                            .font(.footnote)
                    }
                } header: { Text("Storage") } footer: {
                    Text("Approximate logical file sizes, excluding the shared game installation, external or inaccessible folders and symbolic links. No files are modified.")
                }
                Section {
                    Button { prepareBackup() } label: { Label("Export metadata", systemImage: "square.and.arrow.up") }
                    Button {
                        showTools = false
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 400_000_000)
                            if managerAvailable { importing = true }
                        }
                    } label: { Label("Restore metadata", systemImage: "square.and.arrow.down") }
                } header: { Text("Backup") } footer: {
                    Text("JSON backup of editable profile details and favourites, matched by existing container ID. No passwords, tokens, Keychain or game data. Notes and names are not encrypted in the exported file.")
                }
                Section("About") {
                    Text("switchGO v0.3")
                    Text("Built on LiveContainer")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Manager settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showTools = false }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private func toggleFavorite(_ container: LCContainer) {
        guard managerAvailable else { return }
        var item = record(container)
        item.favorite.toggle()
        library.save(item, id: container.folderName)
    }
    private func edit(_ container: LCContainer) {
        guard managerAvailable else { return }
        editing = GOSwitchEditorTarget(id: container.folderName, originalName: container.name, record: record(container))
    }

    @MainActor
    private func authenticate(reason: String) async -> Bool {
        guard !authenticating else { return false }
        authenticating = true
        defer { authenticating = false }
        let context = LAContext()
        var policyError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError) else {
            fail("Set a device passcode before enabling or unlocking the manager lock.")
            return false
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            // Cancellation leaves the manager locked.
            return false
        }
    }
    @MainActor
    private func unlock() async {
        if await authenticate(reason: "Unlock switchGO account manager"), guestUnlocked { unlocked = true }
    }
    @MainActor
    private func changeLock() async {
        guard managerAvailable else { return }
        if await authenticate(reason: lockEnabled ? "Disable switchGO manager lock" : "Enable switchGO manager lock") {
            lockEnabled.toggle()
            unlocked = true
            showTools = false
        }
    }

    @MainActor
    private func prepareBackup() {
        guard managerAvailable else { return }
        var profiles: [String: GOSwitchRecord] = [:]
        for container in model.uiContainers {
            var entry = record(container)
            if entry.nickname.isEmpty { entry.nickname = container.name }
            profiles[container.folderName] = entry.cleaned()
        }
        let backup = GOSwitchBackup(schema: 1, guest: library.scope, exportedAt: Date(),
                                    profiles: profiles)
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            exportDocument = GOSwitchDocument(data: try encoder.encode(backup))
            showTools = false
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                if managerAvailable { exporting = true }
            }
        } catch { fail(error.localizedDescription) }
    }

    @MainActor
    private func receiveBackup(_ result: Result<URL, Error>) {
        guard managerAvailable else { return }
        do {
            let url = try result.get()
            let started = url.startAccessingSecurityScopedResource()
            defer { if started { url.stopAccessingSecurityScopedResource() } }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0 && size <= 2_000_000 else {
                fail("Choose a switchGO metadata JSON file under 2 MB.")
                return
            }
            let data = try Data(contentsOf: url)
            guard data.count <= 2_000_000 else { fail("Backup is too large."); return }
            let backup = try JSONDecoder().decode(GOSwitchBackup.self, from: data)
            guard backup.schema == 1, backup.guest == library.scope else {
                fail("This backup belongs to a different guest installation or schema.")
                return
            }
            let ids = Set(model.uiContainers.map { $0.folderName })
            guard !ids.intersection(backup.profiles.keys).isEmpty else {
                fail("No existing profile IDs match this backup.")
                return
            }
            pendingBackup = backup
            confirmRestore = true
        } catch { fail(error.localizedDescription) }
    }

    private func restoreBackup() {
        guard managerAvailable, let backup = pendingBackup else { return }
        let count = library.merge(backup.profiles, allowed: Set(model.uiContainers.map { $0.folderName }))
        pendingBackup = nil
        fail("Restored metadata for \(count) existing profile(s).")
    }

    @MainActor
    private func calculateStorage() {
        guard managerAvailable, !calculatingStorage else { return }
        calculatingStorage = true
        let items: [(String, String, URL?)] = model.uiContainers.map { container in
            let available = container.storageBookMark == nil && !container.isShared && !model.isAppRunning
            return (container.folderName, displayName(container), available ? container.containerURL : nil)
        }
        Task {
            let result = await Task.detached(priority: .utility) {
                items.map { (id, name, url) in
                    GOSwitchStorageRow(id: id, name: name, bytes: url.flatMap { Self.measure($0) })
                }
            }.value
            if managerAvailable { storage = result }
            calculatingStorage = false
        }
    }
    nonisolated private static func measure(_ root: URL) -> Int64? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let rootInfo = try? root.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]),
              rootInfo.isSymbolicLink != true, rootInfo.isDirectory == true else { return nil }
        var inaccessible = false
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
            options: [], errorHandler: { _, _ in inaccessible = true; return true }) else { return nil }
        var bytes: Int64 = 0
        for case let url as URL in files {
            guard let info = try? url.resourceValues(forKeys: keys) else { inaccessible = true; continue }
            if info.isSymbolicLink == true { files.skipDescendants(); continue }
            if info.isRegularFile == true { bytes += Int64(info.fileSize ?? 0) }
        }
        return inaccessible ? nil : bytes
    }

    @MainActor
    private func createProfile() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard managerAvailable, canCreate, !launching, !name.isEmpty else { return }
        guard !model.uiContainers.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            fail("An account already uses this nickname.")
            return
        }
        guard let appIdentifier = model.appInfo.bundleIdentifier() else {
            fail("Unable to identify this guest application.")
            return
        }
        // Follow the upstream LCAppSettingsView.createFolder allocation and
        // container metadata format. Allocate before touching the filesystem.
        let usedGroups = Set(model.uiContainers.map { $0.keychainGroupId })
        guard let group = (0..<SharedModel.keychainAccessGroupCount).first(where: { !usedGroups.contains($0) }) else {
            fail("No additional container slots are available.")
            return
        }
        let folder = UUID().uuidString
        let container = LCContainer(folderName: folder, name: name, isShared: model.uiIsShared)
        let destination = container.containerURL
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        } catch {
            fail(error.localizedDescription)
            return
        }
        container.makeLCContainerInfoPlist(appIdentifier: appIdentifier, keychainGroupId: group)
        container.reloadInfoPlist()
        guard container.keychainGroupId == group, container.appIdentifier == appIdentifier else {
            // This is a newly allocated directory, never an existing user profile.
            try? FileManager.default.removeItem(at: destination)
            fail("The new container metadata could not be saved.")
            return
        }
        sharedModel.appDataFolderNames.append(folder)
        model.uiContainers.append(container)
        if model.uiSelectedContainer == nil {
            model.uiSelectedContainer = container
        }
        if model.uiDefaultDataFolder == nil {
            model.uiDefaultDataFolder = folder
            model.appInfo.dataUUID = folder
        }
        model.appInfo.containers = model.uiContainers
        newName = ""
        query = ""
        creating = false
    }

    @MainActor
    private func launch(_ container: LCContainer) async {
        guard !launching, !model.isAppRunning, !model.isSigningInProgress,
              !model.uiIsLocked, !model.uiIsHidden,
              !model.appInfo.isLocked, !model.appInfo.isHidden,
              model.uiContainers.contains(where: { $0.folderName == container.folderName }),
              container.storageBookMark == nil || container.resolvedContainerURL != nil else { return }
        guard managerAvailable else { return }
        launching = true
        defer { launching = false }
        // The host may exit while launching a guest. Persist the request first.
        let previous = library.record(for: container.folderName)
        var next = previous
        next.lastLaunch = Date()
        library.save(next, id: container.folderName)
        do {
            try await model.runApp(multitask: false, containerFolderName: container.folderName)
        } catch {
            library.save(previous, id: container.folderName)
            fail(error.localizedDescription)
        }
    }

    private func fail(_ message: String) {
        errorMessage = message
        showError = true
    }

}
