//
//  TabBarController.swift
//  AltStore
//
//  Created by Riley Testut on 9/19/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

@preconcurrency import UIKit
import SwiftUI

extension TabBarController
{
    private enum Tab: Int, CaseIterable
    {
        case myApps
        case help
    }
}

final class TabBarController: UITabBarController
{
    func showKitHelp() { self.selectedIndex = Tab.help.rawValue }
    private var initialSegue: (identifier: String, sender: Any?)?
    
    private var _viewDidAppear = false
    
    
    required init?(coder aDecoder: NSCoder)
    {
        super.init(coder: aDecoder)
        
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.importApp(_:)), name: AppDelegate.importAppDeepLinkNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.presentSources(_:)), name: AppDelegate.addSourceDeepLinkNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.openErrorLog(_:)), name: ToastView.openErrorLogNotification, object: nil)
    }
    
    override func viewDidLoad() 
    {
        super.viewDidLoad()
        debugLog("[TabBarController] viewDidLoad()")
        
        // Keep the original My Apps controller, its cells and operation handling.
        let myApps = self.viewControllers![3] as! UINavigationController
        let help = UIHostingController(rootView: IAppsKitHelpView())
        myApps.tabBarItem = UITabBarItem(title: "اپ‌های من", image: UIImage(systemName: "square.stack.fill"), tag: 0)
        help.tabBarItem = UITabBarItem(title: "حساب و راهنما", image: UIImage(systemName: "person.crop.circle"), tag: 1)
        self.viewControllers = [myApps, help]
        self.selectedIndex = 0
        self.view.semanticContentAttribute = .forceRightToLeft
        myApps.view.semanticContentAttribute = .forceRightToLeft
        self.tabBar.semanticContentAttribute = .forceRightToLeft
        ThemeManager.shared.primaryColor = .systemBlue
        self.tabBar.tintColor = .systemBlue
        self.view.tintColor = .systemBlue
        myApps.navigationBar.tintColor = .systemBlue
        let appearance = UINavigationBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.largeTitleTextAttributes = [.font: UIFont(name: "IRANSansX-Bold", size: 34) ?? .boldSystemFont(ofSize: 34)]
        appearance.titleTextAttributes = [.font: UIFont(name: "IRANSansX-Bold", size: 17) ?? .boldSystemFont(ofSize: 17)]
        myApps.navigationBar.standardAppearance = appearance
        myApps.navigationBar.scrollEdgeAppearance = appearance
    }
    
    override func viewDidAppear(_ animated: Bool)
    {
        super.viewDidAppear(animated)
        debugLog("[TabBarController] viewDidAppear() — TabBarController is now visible")
        
        _viewDidAppear = true
        
        if let (identifier, sender) = self.initialSegue
        {
            self.initialSegue = nil
            self.performSegue(withIdentifier: identifier, sender: sender)
        }
    }
    
    override func performSegue(withIdentifier identifier: String, sender: Any?)
    {
        guard _viewDidAppear else {
            self.initialSegue = (identifier, sender)
            return
        }
        
        super.performSegue(withIdentifier: identifier, sender: sender)
    }
}

extension TabBarController
{
    @objc func presentSources(_ sender: Any)
    {
        if let presentedViewController = self.presentedViewController
        {
            presentedViewController.dismiss(animated: true) {
                self.presentSources(sender)
            }
            
            return
        }
                
        self.selectedIndex = Tab.help.rawValue
    }
}

private extension TabBarController
{
    @objc func importApp(_ notification: Notification)
    {
        self.selectedIndex = Tab.myApps.rawValue
    }

    @objc func openErrorLog(_ notification: Notification)
    {
        self.selectedIndex = Tab.help.rawValue
    }
}
