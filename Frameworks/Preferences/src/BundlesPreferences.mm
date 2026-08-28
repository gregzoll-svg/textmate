#import "BundlesPreferences.h"
#import <BundleEditor/BundleEditor.h>
#import <BundlesManager/BundlesManager.h>
#import <OakFoundation/OakFoundation.h>
#import <OakAppKit/OakUIConstructionFunctions.h>
#import <OakAppKit/OakScopeBarView.h>
#import <ns/ns.h>

static NSUserInterfaceItemIdentifier const kTableColumnIdentifierInstalled   = @"Installed";
static NSUserInterfaceItemIdentifier const kTableColumnIdentifierBundleName  = @"BundleName";
static NSUserInterfaceItemIdentifier const kTableColumnIdentifierWebLink     = @"WebLink";
static NSUserInterfaceItemIdentifier const kTableColumnIdentifierUpdated     = @"Updated";
static NSUserInterfaceItemIdentifier const kTableColumnIdentifierDescription = @"Description";
static NSString* const kSelectedBundleIdentifierDefaultsKey = @"BundlesPreferencesSelectedBundleIdentifier";
static NSString* const kSelectedBundleCategoryDefaultsKey   = @"BundlesPreferencesSelectedCategory";
static NSNotificationName const kBundleInstallationDidChangeNotification = @"BundleInstallationDidChangeNotification";

@interface BundleInstallHelper : NSObject
@property (nonatomic) NSMutableSet* bundlesBeingInstalled;
@property (nonatomic) NSString* bundleInstallActivityText;
@property (nonatomic, getter = isBusy, readonly) BOOL busy;
@property (nonatomic, readonly) NSString* activityText;
@end

@implementation BundleInstallHelper
+ (instancetype)sharedInstance
{
	static BundleInstallHelper* sharedInstance = [self new];
	return sharedInstance;
}

+ (NSSet*)keyPathsForValuesAffectingBusy
{
	return [NSSet setWithObjects:@"bundlesBeingInstalled", nil];
}

+ (NSSet*)keyPathsForValuesAffectingActivityText
{
	return [NSSet setWithObjects:@"bundleInstallActivityText", nil];
}

- (instancetype)init
{
	if(self = [super init])
	{
		_bundlesBeingInstalled = [NSMutableSet set];
	}
	return self;
}

- (BOOL)isBusy
{
	return _bundlesBeingInstalled.count != 0;
}

- (NSString*)activityText
{
	if(_bundleInstallActivityText)
		return _bundleInstallActivityText;

	if(NSDate* date = [NSUserDefaults.standardUserDefaults objectForKey:kUserDefaultsLastBundleUpdateCheckKey])
	{
		NSString* dateString = [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];
#if defined(MAC_OS_X_VERSION_10_15) && (MAC_OS_X_VERSION_10_15 <= MAC_OS_X_VERSION_MAX_ALLOWED)
		if(@available(macos 10.15, *))
			dateString = -[date timeIntervalSinceNow] < 5 ? @"Just now" : [[[NSRelativeDateTimeFormatter alloc] init] localizedStringForDate:date relativeToDate:NSDate.now];
#endif
		return [NSString stringWithFormat:@"Bundle index last updated: %@", dateString];
	}

	return @"";
}

- (void)installBundle:(Bundle*)bundle
{
	if([_bundlesBeingInstalled containsObject:bundle])
		return;

	[self willChangeValueForKey:@"bundlesBeingInstalled"];
	[_bundlesBeingInstalled addObject:bundle];
	[self didChangeValueForKey:@"bundlesBeingInstalled"];

	self.bundleInstallActivityText = [NSString stringWithFormat:@"Installing ‘%@’ bundle…", bundle.name];

	[BundlesManager.sharedInstance installBundles:@[ bundle ] completionHandler:^(NSArray<Bundle*>* bundles){
		if(!bundle.installed)
			self.bundleInstallActivityText = [NSString stringWithFormat:@"Error installing ‘%@’ bundle.", bundle.name];
		else if(bundles.count == 1)
			self.bundleInstallActivityText = [NSString stringWithFormat:@"Installed ‘%@’ bundle.", bundle.name];
		else if(bundles.count == 2)
			self.bundleInstallActivityText = [NSString stringWithFormat:@"Installed ‘%@’ bundle and one dependency.", bundle.name];
		else
			self.bundleInstallActivityText = [NSString stringWithFormat:@"Installed ‘%@’ bundle and %ld dependencies.", bundle.name, bundles.count-1];

		[self willChangeValueForKey:@"bundlesBeingInstalled"];
		[_bundlesBeingInstalled removeObject:bundle];
		[self didChangeValueForKey:@"bundlesBeingInstalled"];
		dispatch_async(dispatch_get_main_queue(), ^{
			[NSNotificationCenter.defaultCenter postNotificationName:kBundleInstallationDidChangeNotification object:bundle];
		});
	}];
}

- (void)uninstallBundle:(Bundle*)bundle
{
	[BundlesManager.sharedInstance uninstallBundle:bundle];
	self.bundleInstallActivityText = [NSString stringWithFormat:@"Uninstalled ‘%@’ bundle.", bundle.name];
	[NSNotificationCenter.defaultCenter postNotificationName:kBundleInstallationDidChangeNotification object:bundle];
}
@end

@interface Bundle (BundlesInstallPreferences)
@property (nonatomic) NSControlStateValue installedCellState;
@end

@implementation Bundle (BundlesInstallPreferences)
+ (NSSet*)keyPathsForValuesAffectingInstalledCellState
{
	return [NSSet setWithObjects:@"installed", @"bundleInstallHelper.bundlesBeingInstalled", nil];
}

- (BundleInstallHelper*)bundleInstallHelper
{
	return BundleInstallHelper.sharedInstance;
}

- (NSControlStateValue)installedCellState
{
	return [self.bundleInstallHelper.bundlesBeingInstalled containsObject:self] ? NSControlStateValueMixed : (self.isInstalled ? NSControlStateValueOn : NSControlStateValueOff);
}

- (void)setInstalledCellState:(NSControlStateValue)newValue
{
	if(self.installedCellState == NSControlStateValueOff && newValue != NSControlStateValueOff)
		[self.bundleInstallHelper installBundle:self];
	else if(self.installedCellState == NSControlStateValueOn && newValue != NSControlStateValueOn)
		[self.bundleInstallHelper uninstallBundle:self];
}
@end

@interface BundlesPreferences () <NSTableViewDelegate>
{
	NSMutableSet*              _enabledCategories;
	NSArrayController*         _arrayController;
	OakScopeBarViewController* _scopeBar;
	NSSearchField*             _searchField;
	NSTableView*               _bundlesTableView;
	NSTextField*               _bundleNameField;
	NSTextField*               _bundleDescriptionField;
	NSButton*                  _bundleEditButton;
	NSButton*                  _bundleInstallButton;
}
@property (nonatomic) NSUInteger selectedIndex;
@end

@implementation BundlesPreferences
- (NSImage*)toolbarItemImage { return [NSWorkspace.sharedWorkspace iconForFileType:@"tmbundle"]; }

- (id)init
{
	if(self = [self initWithNibName:nil bundle:nil])
	{
		self.identifier = @"Bundles";
		self.title      = @"Bundles";

		_enabledCategories = [NSMutableSet set];
		_selectedIndex     = NSNotFound;

		_scopeBar = [[OakScopeBarViewController alloc] init];
		_scopeBar.allowsEmptySelection = YES;
		_scopeBar.controlSize = NSControlSizeSmall;
		[NSNotificationCenter.defaultCenter addObserver:self selector:@selector(bundleInstallationDidChange:) name:kBundleInstallationDidChangeNotification object:nil];
	}
	return self;
}

- (void)dealloc
{
	[NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)bundleInstallationDidChange:(NSNotification*)notification
{
	[self updateBundleInspector];
}

- (NSTableColumn*)columnWithIdentifier:(NSUserInterfaceItemIdentifier)identifier title:(NSString*)title editable:(BOOL)editable width:(CGFloat)width resizingMask:(NSTableColumnResizingOptions)resizingMask
{
	NSTableColumn* tableColumn = [[NSTableColumn alloc] initWithIdentifier:identifier];

	tableColumn.title        = title;
	tableColumn.editable     = editable;
	tableColumn.width        = width;
	tableColumn.resizingMask = resizingMask;

	if(resizingMask == NSTableColumnNoResizing)
	{
		tableColumn.minWidth = width;
		tableColumn.maxWidth = width;
	}

	return tableColumn;
}

- (void)loadView
{
	NSMutableSet* categories = [NSMutableSet set];
	for(Bundle* bundle in BundlesManager.sharedInstance.bundles)
	{
		if(NSString* category = bundle.category)
			[categories addObject:category];
	}
	_scopeBar.labels = [[categories allObjects] sortedArrayUsingSelector:@selector(localizedCompare:)];
	NSString* savedCategory = [NSUserDefaults.standardUserDefaults stringForKey:kSelectedBundleCategoryDefaultsKey];
	NSUInteger savedCategoryIndex = [_scopeBar.labels indexOfObject:savedCategory];
	if(savedCategoryIndex != NSNotFound)
		self.selectedIndex = savedCategoryIndex;

	_searchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
	_searchField.controlSize = NSControlSizeSmall;
	_searchField.font        = [NSFont systemFontOfSize:[NSFont systemFontSizeForControlSize:NSControlSizeSmall]];
	_searchField.action      = @selector(filterStringDidChange:);
	[_searchField.cell setScrollable:YES];
	[_searchField.cell setSendsSearchStringImmediately:YES];

	_arrayController = [[NSArrayController alloc] init];
	_arrayController.avoidsEmptySelection = NO;
	_arrayController.sortDescriptors = @[
		[NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(localizedCompare:)],
		[NSSortDescriptor sortDescriptorWithKey:@"installed" ascending:YES],
		[NSSortDescriptor sortDescriptorWithKey:@"downloadLastUpdated" ascending:YES],
		[NSSortDescriptor sortDescriptorWithKey:@"textSummary" ascending:YES selector:@selector(localizedCompare:)]
	];

	NSTableColumn* installedTableColumn   = [self columnWithIdentifier:kTableColumnIdentifierInstalled   title:@""            editable:YES width:16  resizingMask:NSTableColumnNoResizing];
	NSTableColumn* bundleTableColumn      = [self columnWithIdentifier:kTableColumnIdentifierBundleName  title:@"Bundle"      editable:NO  width:140 resizingMask:NSTableColumnUserResizingMask];
	NSTableColumn* linkTableColumn        = [self columnWithIdentifier:kTableColumnIdentifierWebLink     title:@""            editable:NO  width:16  resizingMask:NSTableColumnNoResizing];
	NSTableColumn* updatedTableColumn     = [self columnWithIdentifier:kTableColumnIdentifierUpdated     title:@"Updated"     editable:NO  width:90  resizingMask:NSTableColumnNoResizing];
	NSTableColumn* descriptionTableColumn = [self columnWithIdentifier:kTableColumnIdentifierDescription title:@"Description" editable:NO  width:140 resizingMask:NSTableColumnAutoresizingMask];

	NSButtonCell* installedCell = [[NSButtonCell alloc] init];
	installedCell.buttonType       = NSButtonTypeSwitch;
	installedCell.allowsMixedState = YES;
	installedCell.controlSize      = NSControlSizeSmall;
	installedCell.title            = @"";
	installedTableColumn.dataCell = installedCell;

	NSButtonCell* linkCell = [[NSButtonCell alloc] init];
	linkCell.buttonType  = NSButtonTypeMomentaryChange;
	linkCell.bezelStyle  = NSBezelStyleInline;
	linkCell.bordered    = NO;
	linkCell.controlSize = NSControlSizeSmall;
	linkCell.title       = @"";
	linkCell.action      = @selector(didClickBundleLink:);
	linkCell.target      = self;
	linkTableColumn.dataCell = linkCell;

	NSDateFormatter* updatedFormatter = [[NSDateFormatter alloc] init];
	updatedFormatter.dateStyle = NSDateFormatterMediumStyle;

	NSTextFieldCell* updatedCell = [[NSTextFieldCell alloc] initTextCell:@""];
	updatedCell.alignment = NSTextAlignmentRight;
	updatedCell.formatter = updatedFormatter;
	updatedTableColumn.dataCell = updatedCell;

	_bundlesTableView = [[NSTableView alloc] initWithFrame:NSZeroRect];
	_bundlesTableView.allowsColumnReordering  = NO;
	_bundlesTableView.columnAutoresizingStyle = NSTableViewLastColumnOnlyAutoresizingStyle;
	_bundlesTableView.delegate                = self;
	_bundlesTableView.backgroundColor         = NSColor.controlBackgroundColor;
	_bundlesTableView.usesAlternatingRowBackgroundColors = YES;
	_bundlesTableView.selectionHighlightStyle = NSTableViewSelectionHighlightStyleRegular;

	for(NSTableColumn* tableColumn in @[ installedTableColumn, bundleTableColumn, linkTableColumn, updatedTableColumn, descriptionTableColumn ])
		[_bundlesTableView addTableColumn:tableColumn];
	[_bundlesTableView setIndicatorImage:[NSImage imageNamed:@"NSAscendingSortIndicator"] inTableColumn:bundleTableColumn];

	NSScrollView* scrollView = [[NSScrollView alloc] initWithFrame:NSZeroRect];
	scrollView.hasVerticalScroller   = YES;
	scrollView.hasHorizontalScroller = NO;
	scrollView.autohidesScrollers    = YES;
	scrollView.borderType            = NSBezelBorder;
	scrollView.drawsBackground       = YES;
	scrollView.backgroundColor       = NSColor.controlBackgroundColor;
	scrollView.documentView          = _bundlesTableView;

	NSButton* updateBundlesCheckbox = [NSButton checkboxWithTitle:@"Check for and install updates automatically" target:nil action:nil];
	NSButton* installLocalBundleButton = [NSButton buttonWithTitle:@"Install Bundle…" target:self action:@selector(installLocalBundle:)];

	_bundleNameField = [NSTextField labelWithString:@"Select a bundle"];
	_bundleNameField.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
	_bundleDescriptionField = [NSTextField wrappingLabelWithString:@"Choose a bundle to see its description and installation status."];
	_bundleDescriptionField.textColor = NSColor.secondaryLabelColor;
	_bundleDescriptionField.maximumNumberOfLines = 3;
	_bundleEditButton = [NSButton buttonWithTitle:@"Edit Bundle…" target:self action:@selector(editSelectedBundle:)];
	_bundleEditButton.enabled = NO;
	_bundleInstallButton = [NSButton buttonWithTitle:@"Install" target:self action:@selector(toggleSelectedBundleInstallation:)];
	_bundleInstallButton.enabled = NO;

	NSStackView* bundleDetails = [NSStackView stackViewWithViews:@[ _bundleNameField, _bundleDescriptionField ]];
	bundleDetails.orientation = NSUserInterfaceLayoutOrientationVertical;
	bundleDetails.alignment = NSLayoutAttributeLeading;
	bundleDetails.spacing = 4;

	NSVisualEffectView* inspector = [[NSVisualEffectView alloc] init];
	inspector.material = NSVisualEffectMaterialAppearanceBased;
	if(@available(macos 10.14, *))
		inspector.material = NSVisualEffectMaterialContentBackground;
	inspector.blendingMode = NSVisualEffectBlendingModeWithinWindow;
	inspector.state = NSVisualEffectStateFollowsWindowActiveState;
	inspector.wantsLayer = YES;
	inspector.layer.cornerRadius = 10;
	NSStackView* bundleActions = [NSStackView stackViewWithViews:@[ _bundleEditButton, _bundleInstallButton ]];
	bundleActions.orientation = NSUserInterfaceLayoutOrientationHorizontal;
	bundleActions.spacing = 8;
	NSDictionary* inspectorViews = @{ @"details": bundleDetails, @"actions": bundleActions };
	OakAddAutoLayoutViewsToSuperview(inspectorViews.allValues, inspector);
	[inspector addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-[details]-(>=12)-[actions]-|" options:NSLayoutFormatAlignAllCenterY metrics:nil views:inspectorViews]];
	[inspector addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|-[details]-|" options:0 metrics:nil views:inspectorViews]];

	NSTextField* statusTextField = [NSTextField labelWithString:@""];
	statusTextField.textColor = NSColor.secondaryLabelColor;
	statusTextField.font = [NSFont messageFontOfSize:NSFont.smallSystemFontSize];

	NSProgressIndicator* progressIndicator = [[NSProgressIndicator alloc] initWithFrame:NSZeroRect];
	progressIndicator.controlSize          = NSControlSizeSmall;
	progressIndicator.displayedWhenStopped = NO;
	progressIndicator.style                = NSProgressIndicatorStyleSpinning;

	NSView* footerView = [[NSView alloc] initWithFrame:NSZeroRect];

	NSDictionary* footerViews = @{
		@"divider": OakCreateNSBoxSeparator(),
		@"spinner": progressIndicator,
		@"status":  statusTextField,
	};
	OakAddAutoLayoutViewsToSuperview(footerViews.allValues, footerView);
	[footerView addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|[divider]|"                        options:0 metrics:nil views:footerViews]];
	[footerView addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-[spinner]-(>=8)-[status]-(>=8)-|" options:NSLayoutFormatAlignAllCenterY metrics:nil views:footerViews]];
	[footerView addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|[divider(==1)]-4-[status]-4-|"     options:0 metrics:nil views:footerViews]];
	[statusTextField.centerXAnchor constraintEqualToAnchor:footerView.centerXAnchor].active = YES;

	NSDictionary* views = @{
		@"scopeBar":      _scopeBar.view,
		@"search":        _searchField,
		@"scrollView":    scrollView,
		@"updateBundles": updateBundlesCheckbox,
		@"installLocal":  installLocalBundleButton,
		@"inspector":     inspector,
		@"footer":        footerView,
	};

	NSView* view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 700, 560)];
	OakAddAutoLayoutViewsToSuperview(views.allValues, view);

	[view addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-8-[scopeBar]-(>=8)-[search(>=50,<=100,==100@250)]-8-|"        options:NSLayoutFormatAlignAllCenterY metrics:nil views:views]];
	[view addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-[scrollView(>=50)]-|"                                         options:0 metrics:nil views:views]];
	[view addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-[inspector]-|"                                               options:0 metrics:nil views:views]];
	[view addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|-[updateBundles]-(>=8)-[installLocal]-|"                       options:NSLayoutFormatAlignAllCenterY metrics:nil views:views]];
	[view addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"H:|[footer]|"                                                     options:NSLayoutFormatAlignAllCenterY metrics:nil views:views]];
	[view addConstraints:[NSLayoutConstraint constraintsWithVisualFormat:@"V:|-8-[search]-8-[scrollView(>=120)]-8-[inspector]-8-[updateBundles]-20-[footer]|" options:0 metrics:nil views:views]];

	// ============
	// = Bindings =
	// ============

	[_arrayController bind:NSContentBinding toObject:BundlesManager.sharedInstance withKeyPath:@"bundles" options:nil];
	[_scopeBar bind:NSValueBinding toObject:self withKeyPath:@"selectedIndex" options:nil];

	[_bundlesTableView bind:NSContentBinding          toObject:_arrayController withKeyPath:@"arrangedObjects" options:nil];
	[_bundlesTableView bind:NSSelectionIndexesBinding toObject:_arrayController withKeyPath:@"selectionIndexes" options:nil];

	[installedTableColumn   bind:NSValueBinding toObject:_arrayController withKeyPath:@"arrangedObjects.installedCellState" options:nil];
	[bundleTableColumn      bind:NSValueBinding toObject:_arrayController withKeyPath:@"arrangedObjects.name" options:nil];
	[updatedTableColumn     bind:NSValueBinding toObject:_arrayController withKeyPath:@"arrangedObjects.downloadLastUpdated" options:nil];
	[descriptionTableColumn bind:NSValueBinding toObject:_arrayController withKeyPath:@"arrangedObjects.textSummary" options:nil];

	[updateBundlesCheckbox bind:NSValueBinding toObject:NSUserDefaultsController.sharedUserDefaultsController withKeyPath:@"values.disableBundleUpdates" options:@{ NSValueTransformerNameBindingOption: NSNegateBooleanTransformerName }];

	[progressIndicator bind:NSAnimateBinding toObject:BundleInstallHelper.sharedInstance withKeyPath:@"busy" options:nil];
	[statusTextField   bind:NSValueBinding   toObject:BundleInstallHelper.sharedInstance withKeyPath:@"activityText" options:nil];

	self.view = view;
	[self updateBundleInspector];
	dispatch_async(dispatch_get_main_queue(), ^{
		[self filterStringDidChange:nil];
		NSString* savedIdentifier = [NSUserDefaults.standardUserDefaults stringForKey:kSelectedBundleIdentifierDefaultsKey];
		NSUInteger index = [_arrayController.arrangedObjects indexOfObjectPassingTest:^BOOL(Bundle* bundle, NSUInteger idx, BOOL* stop) {
			return [bundle.identifier.UUIDString isEqual:savedIdentifier];
		}];
		if(index != NSNotFound)
		{
			_arrayController.selectionIndex = index;
			[_bundlesTableView scrollRowToVisible:index];
		}
	});
}

- (void)installLocalBundle:(id)sender
{
	NSOpenPanel* panel = NSOpenPanel.openPanel;
	panel.message = @"Choose one or more TextMate bundles to install.";
	panel.allowedFileTypes = @[ @"tmbundle", @"tmBundle" ];
	panel.allowsMultipleSelection = YES;
	panel.canChooseDirectories = YES;
	[panel beginSheetModalForWindow:self.view.window completionHandler:^(NSModalResponse response) {
		if(response == NSModalResponseOK)
			[BundlesManager.sharedInstance installBundleItemsAtPaths:[panel.URLs valueForKey:@"path"]];
	}];
}

- (void)toggleSelectedBundleInstallation:(id)sender
{
	Bundle* bundle = _arrayController.selectedObjects.firstObject;
	if(!bundle)
		return;
	if(bundle.isInstalled)
		[BundleInstallHelper.sharedInstance uninstallBundle:bundle];
	else
		[BundleInstallHelper.sharedInstance installBundle:bundle];
	[self updateBundleInspector];
}

- (void)editSelectedBundle:(id)sender
{
	Bundle* bundle = _arrayController.selectedObjects.firstObject;
	bundles::item_ptr item = bundle.identifier ? bundles::lookup(to_s(bundle.identifier)) : bundles::item_ptr();
	if(item)
		[BundleEditor.sharedInstance revealBundleItem:item];
	else
		NSBeep();
}

- (void)updateBundleInspector
{
	Bundle* bundle = _arrayController.selectedObjects.firstObject;
	if(!bundle)
	{
		_bundleNameField.stringValue = @"Select a bundle";
		_bundleDescriptionField.stringValue = @"Choose a bundle to see its description and installation status.";
		_bundleEditButton.enabled = NO;
		_bundleInstallButton.enabled = NO;
		return;
	}

	_bundleNameField.stringValue = bundle.name ?: @"Untitled Bundle";
	_bundleDescriptionField.stringValue = OakNotEmptyString(bundle.textSummary) ? bundle.textSummary : @"No description is available for this bundle.";
	_bundleEditButton.enabled = bundle.isInstalled && bundles::lookup(to_s(bundle.identifier));
	_bundleInstallButton.title = bundle.isInstalled ? @"Remove" : @"Install";
	_bundleInstallButton.enabled = !BundleInstallHelper.sharedInstance.isBusy && (!bundle.isMandatory || !bundle.isInstalled);
}

- (void)viewWillAppear
{
	BundleInstallHelper.sharedInstance.bundleInstallActivityText = nil;
}

- (void)viewDidAppear
{
	NSResponder* firstResponder = self.view.window.firstResponder;
	if(!firstResponder || firstResponder == self.view.window || ([firstResponder isKindOfClass:[NSView class]] && [(NSView*)firstResponder isDescendantOf:self.view]))
		[self.view.window makeFirstResponder:_bundlesTableView];
}

- (void)setSelectedIndex:(NSUInteger)newSelectedIndex
{
	_selectedIndex = newSelectedIndex;
	[_enabledCategories removeAllObjects];
	if(_selectedIndex < _scopeBar.labels.count)
	{
		[_enabledCategories addObject:_scopeBar.labels[_selectedIndex]];
		[NSUserDefaults.standardUserDefaults setObject:_scopeBar.labels[_selectedIndex] forKey:kSelectedBundleCategoryDefaultsKey];
	}
	else
		[NSUserDefaults.standardUserDefaults removeObjectForKey:kSelectedBundleCategoryDefaultsKey];
	[self filterStringDidChange:self];
}

- (void)filterStringDidChange:(id)sender
{
	NSMutableArray* predicates = [NSMutableArray array];
	if(OakNotEmptyString(_searchField.stringValue))
		[predicates addObject:[NSPredicate predicateWithFormat:@"name CONTAINS[cd] %@", _searchField.stringValue]];
	if(_enabledCategories.count)
		[predicates addObject:[NSPredicate predicateWithFormat:@"category IN %@", _enabledCategories]];
	_arrayController.filterPredicate = [NSCompoundPredicate andPredicateWithSubpredicates:predicates];
	[_arrayController rearrangeObjects];
}

// ========================
// = NSTableView Delegate =
// ========================

- (void)tableView:(NSTableView*)aTableView didClickTableColumn:(NSTableColumn*)aTableColumn
{
	NSDictionary* map = @{
		kTableColumnIdentifierInstalled:   @"installed",
		kTableColumnIdentifierBundleName:  @"name",
		kTableColumnIdentifierUpdated:     @"downloadLastUpdated",
		kTableColumnIdentifierDescription: @"textSummary"
	};

	NSString* key = map[aTableColumn.identifier];
	if(!key)
		return;

	NSMutableArray* descriptors = [_arrayController.sortDescriptors mutableCopy];

	NSInteger i = 0;
	while(i < descriptors.count && ![_arrayController.sortDescriptors[i].key isEqualToString:key])
		++i;

	if(i == descriptors.count)
		return;

	NSSortDescriptor* descriptor = descriptors[i];
	descriptor = i == 0 || !descriptor.ascending ? [descriptor reversedSortDescriptor] : descriptor;
	[descriptors removeObjectAtIndex:i];
	[descriptors insertObject:descriptor atIndex:0];

	_arrayController.sortDescriptors = descriptors;

	for(NSTableColumn* tableColumn in [_bundlesTableView tableColumns])
		[aTableView setIndicatorImage:nil inTableColumn:tableColumn];
	[aTableView setIndicatorImage:[NSImage imageNamed:(descriptor.ascending ? @"NSAscendingSortIndicator" : @"NSDescendingSortIndicator")] inTableColumn:aTableColumn];
}

- (void)tableViewSelectionDidChange:(NSNotification*)notification
{
	Bundle* bundle = _arrayController.selectedObjects.firstObject;
	if(bundle.identifier)
		[NSUserDefaults.standardUserDefaults setObject:bundle.identifier.UUIDString forKey:kSelectedBundleIdentifierDefaultsKey];
	[self updateBundleInspector];
}

- (void)tableView:(NSTableView*)aTableView willDisplayCell:(id)aCell forTableColumn:(NSTableColumn*)aTableColumn row:(NSInteger)rowIndex
{
	if([aTableColumn.identifier isEqualToString:kTableColumnIdentifierWebLink])
	{
		Bundle* bundle = _arrayController.arrangedObjects[rowIndex];
		BOOL enabled = bundle.htmlURL ? YES : NO;
		[aCell setEnabled:enabled];
		[aCell setImage:enabled ? [NSImage imageNamed:@"NSFollowLinkFreestandingTemplate"] : nil];
	}
	else if([aTableColumn.identifier isEqualToString:kTableColumnIdentifierInstalled])
	{
		Bundle* bundle = _arrayController.arrangedObjects[rowIndex];
		[aCell setEnabled:!bundle.isMandatory || !bundle.isInstalled];
	}
}

- (BOOL)tableView:(NSTableView*)aTableView shouldEditTableColumn:(NSTableColumn*)aTableColumn row:(NSInteger)rowIndex
{
	if([aTableColumn.identifier isEqualToString:kTableColumnIdentifierInstalled])
	{
		Bundle* bundle = _arrayController.arrangedObjects[rowIndex];
		return bundle.installedCellState != NSControlStateValueMixed;
	}
	return NO;
}

- (BOOL)tableView:(NSTableView*)aTableView shouldSelectRow:(NSInteger)rowIndex
{
	NSInteger clickedColumn = aTableView.clickedColumn;
	return clickedColumn != [aTableView columnWithIdentifier:kTableColumnIdentifierInstalled] && clickedColumn != [aTableView columnWithIdentifier:kTableColumnIdentifierWebLink];
}

- (void)didClickBundleLink:(NSTableView*)aTableView
{
	NSInteger rowIndex = aTableView.clickedRow;
	Bundle* bundle = _arrayController.arrangedObjects[rowIndex];
	if(bundle.htmlURL)
		[NSWorkspace.sharedWorkspace openURL:bundle.htmlURL];
}
@end
