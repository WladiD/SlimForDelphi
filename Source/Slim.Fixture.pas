// ======================================================================
// Copyright (c) 2026 Waldemar Derr. All rights reserved.
//
// Licensed under the MIT license. See included LICENSE file for details.
// ======================================================================

unit Slim.Fixture;

interface

uses

  System.Classes,
  System.Contnrs,
  System.Generics.Collections,
  System.Rtti,
  System.SyncObjs,
  System.SysUtils,
  System.Types,
  System.TypInfo,

  Slim.Common,
  Slim.List;

type

  /// <summary>
  ///   Determines how method calls should be synchronized
  /// </summary>
  TSyncMode = (
    smUndefined,
    /// <summary>
    ///   Method calls are not synchronized, i.e., they are executed directly from the thread
    ///   where the executor is active.
    /// </summary>
    smUnsynchronized,
    /// <summary>
    ///   The method is executed in a separate Synchronize call.
    /// </summary>
    smSynchronized,
    /// <summary>
    ///   The method call is synchronized from a inner delayed method.
    /// </summary>
    smSynchronizedAndDelayed,
    /// <summary>
    ///   Same as smSynchronizedAndDelayed, but the event must be triggered manually.
    /// </summary>
    smSynchronizedAndDelayedManual);

  TDelayedInfo = record
    Owner: TComponent;
    /// <summary>
    ///   If ManualDelayedEvent is false, TSlimFixture.TriggerDelayedEvent is called automatically.
    ///   Otherwise it must be called by the implementing TSlimFixture manually.
    /// </summary>
    ManualDelayedEvent: Boolean;
  end;

  /// <summary>
  ///   Classes with this attribute are automatically considered by the TSlimFixtureResolver
  /// </summary>
  SlimFixtureAttribute = class(TCustomAttribute)
  private
    FName     : String;
    FNamespace: String;
  public
    constructor Create(const AName: String; const ANamespace: String = '');
    property Name: String read FName;
    property Namespace: String read FNamespace;
  end;

  SlimMemberSyncModeAttribute = class(TCustomAttribute)
  private
    FSyncMode: TSyncMode;
  public
    constructor Create(ASyncMode: TSyncMode);
    property SyncMode: TSyncMode read FSyncMode;
  end;

  /// <summary>
  /// Base class for all fixtures
  /// </summary>
  {$RTTI EXPLICIT METHODS([vcPublic, vcPublished]) PROPERTIES([vcPublic, vcPublished]) FIELDS([]) }
  TSlimFixture = class
  private
    FDelayedCallsInFlight: Integer;
    FDelayedExceptionReported: Boolean;
    FReleasedByOwner: Boolean;
    procedure FreeByOwner;
    procedure ReleaseByOwner;
  protected
    FDelayedEvent: TEvent;
    FDelayedException: Exception;
    FDelayedOwner: TComponent;
    /// <summary>
    ///   Ignores the rest of the page (IgnoreAllTests) or of the script table (IgnoreScriptTest).
    ///   AMessage goes to the Slim log only, FitNesse gets the bare tag (see ESlimIgnore).
    /// </summary>
    procedure IgnoreAllTests(const AMessage: String = '');
    procedure IgnoreScriptTest(const AMessage: String = '');
    procedure StopSuite(const AMessage: String = '');
    procedure StopTest(const AMessage: String = '');
    /// <summary>
    ///   Keeps an exception of a delayed call for the executor thread, which raises it again once
    ///   the delayed event fired. Called inside an exception handler, it hands the exception to
    ///   OnUnexpectedException right away: that handler is the last place where the thread that
    ///   raised the exception still knows where it came from.
    /// </summary>
    procedure SetDelayedException(AException: Exception);
    procedure CheckAndRaiseDelayedException;
    /// <summary>
    ///   True, if the pending delayed exception was already handed to OnUnexpectedException. Whoever
    ///   catches it after CheckAndRaiseDelayedException must not report it a second time.
    /// </summary>
    function DelayedExceptionReported: Boolean;
    /// <summary>
    ///   Hands AException to OnUnexpectedException, unless it is one of the standard exceptions of
    ///   Slim. Returns True, if the hook was called. To be called inside the exception handler.
    /// </summary>
    class function ReportUnexpectedException(AException: Exception): Boolean; static;
    /// <summary>
    ///   Marks the begin of a delayed member call on this instance. While a delayed call is in
    ///   flight, the owning TSlimFixtureDictionary does not free the instance but leaves that to
    ///   EndDelayedCall, so a method that still runs (e.g. in a modal dialog) keeps its instance.
    /// </summary>
    procedure BeginDelayedCall;
    /// <summary>
    ///   Marks the end of a delayed member call. Frees the instance, if its owner let go meanwhile.
    ///   Self must not be touched after this call.
    /// </summary>
    procedure EndDelayedCall;
  public
    /// <summary>
    ///   Diagnostic hook: called when the owner of a fixture lets go while delayed calls on it are
    ///   still in flight (the instance then lives on until the last of them ends). Runs in the
    ///   thread that releases the fixture, usually the executor thread, with the instance still
    ///   alive; the second argument is the number of calls in flight.
    /// </summary>
    class var OnReleasedWhileDelayedCallInFlight: TProc<TSlimFixture, Integer>;
    /// <summary>
    ///   Diagnostic hook: called for every exception that Slim reports with its class name
    ///   ("__EXCEPTION__:EAccessViolation: ..."), i.e. for everything a fixture raises but the
    ///   standard exceptions of Slim itself (ESlimStandardException: NO_CLASS, ABORT_SLIM_TEST, ...).
    ///   The response to FitNesse carries class name and message only, so the hook is the place to
    ///   record the call stack. It runs in the thread that caught the exception - the main thread
    ///   for synchronized and delayed members, the executor thread otherwise - and inside the
    ///   exception handler, where whatever keeps track of the exceptions of a thread still knows
    ///   this one. Each exception is reported once. The hook only observes: an exception it raises
    ///   itself is counted in OnUnexpectedExceptionFailures and dropped.
    /// </summary>
    class var OnUnexpectedException: TProc<Exception>;
    /// <summary>
    ///   Number of calls of OnUnexpectedException that ended with an exception of the hook itself.
    /// </summary>
    class var OnUnexpectedExceptionFailures: Integer;
    destructor Destroy; override;
    /// <summary>
    ///   Tells the owner of the instance where to destroy it. A fixture that owns objects of the
    ///   main thread (windows, timers, components of a form) returns True: an owner that lets go
    ///   in another thread then hands the destruction over to the main thread and waits for it.
    ///   Destroying a window from a foreign thread fails, while its window procedure instance is
    ///   freed regardless - the next message to that window calls into freed memory.
    ///   The default is False: a host whose main thread serves no synchronize queue would never
    ///   run the handover.
    /// </summary>
    function  DestroyInMainThread: Boolean; virtual;
    function  HasDelayedInfo(AMember: TRttiMember; var AInfo: TDelayedInfo): Boolean; virtual;
    procedure InitDelayedEvent;
    function  SyncMode(AMember: TRttiMember): TSyncMode; virtual;
    function  SystemUnderTest: TObject; virtual;
    procedure TriggerDelayedEvent; virtual;
    procedure WaitForDelayedEvent;
    property DelayedOwner: TComponent read FDelayedOwner write FDelayedOwner;
  end;

  /// <summary>
  ///   Watches over a scheduled step of a delayed call. The step lives in a component owned by
  ///   AOwner, usually a timer on a form: if that owner is destroyed before the step ran, the guard
  ///   dies with it and wakes the waiting executor thread with an exception, instead of leaving it
  ///   in WaitForDelayedEvent forever. The step disarms the guard when it starts.
  ///   The executor guards the delayed call itself this way. A member with a manual delayed event
  ///   that schedules a further step on a component - a retry, a continuation - guards that step
  ///   the same way: create the guard, schedule the step, and call Disarm first thing in the step,
  ///   or right away if scheduling it failed. A guard left armed reports a dropped call when its
  ///   owner dies, however much later that is.
  /// </summary>
  TSlimDelayedCallGuard = class(TComponent)
  private
    FFixture   : TSlimFixture;
    FMemberName: String;
    FOwnerName : String;
  public
    constructor Create(AOwner: TComponent; AFixture: TSlimFixture; const AMemberName: String); reintroduce;
    destructor Destroy; override;
    /// <summary>
    ///   Ends the watch and frees the guard. The guard must not be touched after this call.
    /// </summary>
    procedure Disarm;
  end;

  /// <summary>
  /// Implements the methods of the decision table:
  /// https://fitnesse.org/FitNesse/UserGuide/WritingAcceptanceTests/SliM/DecisionTable.html
  ///
  /// The public methods of this class are called in this order:
  /// 1. Table
  /// 2. Next the BeginTable method is called.
  ///    Use this for initializations if you want to.
  /// Then for each row in the table:
  ///   2.1. The Reset method is called, just in case you want to prepare or clean up.
  ///   2.2. Then all the inputs are loaded by calling the appropriate Set* methods
  ///        (must be implemented in the derived class).
  ///   2.3. Then the Execute method of the fixture is called.
  ///   2.4  Finally all the output functions are called
  /// 3. Finally the EndTable method is called.
  ///    Use this for closedown and cleanup if you want to.
  /// </summary>
  TSlimDecisionTableFixture = class(TSlimFixture)
  public
    procedure Table(AList: TSlimList); virtual;
    procedure BeginTable; virtual;
    procedure Reset; virtual;
    procedure Execute; virtual;
    procedure EndTable; virtual;
  end;

  /// <summary>
  /// Implements the methods of the dynamic decision table:
  /// https://fitnesse.org/FitNesse/UserGuide/WritingAcceptanceTests/SliM/DynamicDecisionTable.html
  /// </summary>
  TSlimDynamicDecisionTableFixture = class(TSlimDecisionTableFixture)
  public
    function  &Get(const AFieldName: String): String; virtual;
    procedure &Set(const AFieldName, AFieldValue: String); virtual;
  end;

  TSlimFixtureClass = class of TSlimFixture;
  TSymbolResolveFunc = function(const AValue: String): String of object;
  TSymbolObjectFunc = function(const AValue: String; AClass: TClass): TObject of object;

  /// <summary>
  ///   Owning dictionary of the fixture instances. A fixture with a delayed call in flight is not
  ///   freed on removal, but hands its destruction over to the end of that call.
  /// </summary>
  TSlimFixtureDictionary = class(TObjectDictionary<String, TSlimFixture>)
  private
    FOwnsFixtures: Boolean;
  protected
    procedure ValueNotify(const Value: TSlimFixture; Action: TCollectionNotification); override;
  public
    constructor Create(Ownerships: TDictionaryOwnerships; ACapacity: NativeInt = 0);
  end;

  /// <summary>
  ///   Owning list of fixture instances (library instances, stacked script table actors). Releases
  ///   them the way TSlimFixtureDictionary does.
  /// </summary>
  TSlimFixtureList = class(TObjectList)
  protected
    procedure Notify(Ptr: Pointer; Action: TListNotification); override;
  end;

  TScriptTableActorStack = class(TSlimFixture)
  private
    FInstances: TSlimFixtureDictionary;
    FList     : TObjectList;
    procedure RaiseNoScriptTableActorInstances;
  public
    constructor Create(AInstances: TSlimFixtureDictionary);
    destructor  Destroy; override;
    function  GetFixture: TSlimFixture;
    procedure PopFixture;
    procedure PushFixture;
    property  Instances: TSlimFixtureDictionary read FInstances write FInstances;
  end;

  TSlimFixtureResolver = class
  private
    FRttiContext      : TRttiContext;
    FSymbolObjectFunc : TSymbolObjectFunc;
    FSymbolResolveFunc: TSymbolResolveFunc;
  protected
    class var FFixtures: TClassList;
    class constructor Create;
    class destructor  Destroy;
    class procedure RegisterFixture(AFixtureClass: TSlimFixtureClass);
  public
    constructor Create;
    destructor Destroy; override;
    function GetParamValue(AParamType: TRttiType; AValueRaw: TSlimEntry): TValue;
    function GetRttiInstanceTypeFromInstance(Instance: TObject): TRttiInstanceType;
    function TryGetSlimFixture(const AFixtureName: String; AImportedNamespaces: TStrings; out AClassType: TRttiInstanceType): Boolean;
    function TryGetSlimMethod(AInstance: TRttiInstanceType; const AName: String; ARawStmt: TSlimList; AArgStartIndex: Integer; out ASlimMethod: TRttiMethod; out AInvokeArgs: TArray<TValue>): Boolean;
    function TryGetSlimProperty(AInstance: TRttiInstanceType; const AName: String; ARawStmt: TSlimList; AArgStartIndex: Integer; out ASlimProperty: TRttiProperty; out AInvokeArg: TValue): Boolean;
    property SymbolObjectFunc: TSymbolObjectFunc read FSymbolObjectFunc write FSymbolObjectFunc;
    property SymbolResolveFunc: TSymbolResolveFunc read FSymbolResolveFunc write FSymbolResolveFunc;
  end;

procedure RegisterSlimFixture(AFixtureClass: TSlimFixtureClass);

implementation

type

  ISlimMainThreadFree = interface
    ['{5E1B0C52-6C0E-4B5D-9A63-0F0B6C2D7A41}']
    procedure Run;
    procedure WaitAndRaise;
  end;

  /// <summary>
  ///   Carries the destruction of a fixture from the releasing thread to the main thread. The
  ///   releasing thread waits for it, unless it gets terminated meanwhile: a host that shuts down
  ///   waits for its server threads without serving the synchronize queue, and both would wait
  ///   forever. The destruction then stays queued for the main thread.
  /// </summary>
  TSlimMainThreadFree = class(TInterfacedObject, ISlimMainThreadFree)
  private
    const
      WaitSliceMs = 20;
    var
    FDone     : TEvent;
    FException: Exception;
    FFixture  : TSlimFixture;
  public
    constructor Create(AFixture: TSlimFixture);
    destructor Destroy; override;
    procedure Run;
    procedure WaitAndRaise;
  end;

{ TSlimMainThreadFree }

constructor TSlimMainThreadFree.Create(AFixture: TSlimFixture);
begin
  inherited Create;
  FFixture := AFixture;
  FDone := TEvent.Create(nil, True, False, '');
end;

destructor TSlimMainThreadFree.Destroy;
begin
  FException.Free;
  FDone.Free;
  inherited;
end;

procedure TSlimMainThreadFree.Run;
begin
  try
    try
      FFixture.Free;
    except
      FException := Exception(AcquireExceptionObject);
    end;
  finally
    FDone.SetEvent;
  end;
end;

procedure TSlimMainThreadFree.WaitAndRaise;
begin
  var Current: TThread := TThread.Current;
  while FDone.WaitFor(WaitSliceMs) = wrTimeout do
  begin
    if not Current.ExternalThread and TThread.CheckTerminated then
      Exit;
  end;

  if Assigned(FException) then
  begin
    var DestroyException: Exception := FException;
    FException := nil;
    raise DestroyException;
  end;
end;

procedure RegisterSlimFixture(AFixtureClass: TSlimFixtureClass);
begin
  TSlimFixtureResolver.RegisterFixture(AFixtureClass);
end;

{ SlimFixtureAttribute }

constructor SlimFixtureAttribute.Create(const AName: String; const ANamespace: String);
begin
  inherited Create;
  FName := AName;
  FNamespace := ANamespace;
end;

{ SlimMethodSyncModeAttribute }

constructor SlimMemberSyncModeAttribute.Create(ASyncMode: TSyncMode);
begin
  FSyncMode := ASyncMode;
end;

{ TSlimFixture }

destructor TSlimFixture.Destroy;
begin
  try
    CheckAndRaiseDelayedException;
  finally
    FDelayedException.Free;
    FDelayedEvent.Free;
    inherited;
  end;
end;

function TSlimFixture.DestroyInMainThread: Boolean;
begin
  Result := False;
end;

function TSlimFixture.HasDelayedInfo(AMember: TRttiMember; var AInfo: TDelayedInfo): Boolean;
begin
  AInfo := Default(TDelayedInfo);
  if Assigned(FDelayedOwner) then
  begin
    AInfo.Owner := FDelayedOwner;
    var Attr := AMember.GetAttribute(SlimMemberSyncModeAttribute);
    AInfo.ManualDelayedEvent := Assigned(Attr) and (SlimMemberSyncModeAttribute(Attr).SyncMode = smSynchronizedAndDelayedManual);
    Result := True;
  end
  else
  begin
    Result := False;
  end;
end;

procedure TSlimFixture.InitDelayedEvent;
begin
  FreeAndNil(FDelayedException);
  FDelayedExceptionReported := False;

  if not Assigned(FDelayedEvent) then
    FDelayedEvent := TEvent.Create(nil, True, False, '')
  else
    FDelayedEvent.ResetEvent;
end;

procedure TSlimFixture.IgnoreAllTests(const AMessage: String);
begin
  raise ESlimIgnoreAllTests.Create(AMessage);
end;

procedure TSlimFixture.IgnoreScriptTest(const AMessage: String);
begin
  raise ESlimIgnoreScriptTest.Create(AMessage);
end;

procedure TSlimFixture.StopSuite(const AMessage: String);
begin
  raise ESlimStopSuite.Create(AMessage);
end;

procedure TSlimFixture.StopTest(const AMessage: String);
begin
  raise ESlimStopTest.Create(AMessage);
end;

function TSlimFixture.SyncMode(AMember: TRttiMember): TSyncMode;
begin
  Result := smUnsynchronized;
end;

/// <summary>
///   Each fixture may define a particular object, which is used, when the requested method is not
///   exists in the fixture.
/// </summary>
function TSlimFixture.SystemUnderTest: TObject;
begin
  Result := nil;
end;

procedure TSlimFixture.TriggerDelayedEvent;
begin
  if Assigned(FDelayedEvent) then
    FDelayedEvent.SetEvent;
end;

procedure TSlimFixture.SetDelayedException(AException: Exception);
begin
  FDelayedException.Free;
  FDelayedException := AException;
  // ExceptAddr tells whether this thread is inside an exception handler. ExceptObject does not:
  // an exception taken over with AcquireExceptionObject is no longer the current one. Outside of
  // a handler nothing knows the origin of AException, so the executor thread reports it when it
  // raises it.
  FDelayedExceptionReported := Assigned(AException) and (ExceptAddr <> nil) and
    ReportUnexpectedException(AException);
end;

procedure TSlimFixture.CheckAndRaiseDelayedException;
var
  LDelayedException: Exception;
begin
  if Assigned(FDelayedException) then
  begin
    LDelayedException := FDelayedException;
    FDelayedException := nil;
    FDelayedExceptionReported := False;
    raise LDelayedException;
  end;
end;

function TSlimFixture.DelayedExceptionReported: Boolean;
begin
  Result := Assigned(FDelayedException) and FDelayedExceptionReported;
end;

class function TSlimFixture.ReportUnexpectedException(AException: Exception): Boolean;
begin
  Result := Assigned(OnUnexpectedException) and not (AException is ESlimStandardException);
  if not Result then
    Exit;
  try
    OnUnexpectedException(AException);
  except
    on Exception do
      AtomicIncrement(OnUnexpectedExceptionFailures);
  end;
end;

procedure TSlimFixture.WaitForDelayedEvent;
begin
  if Assigned(FDelayedEvent) then
  begin
    FDelayedEvent.WaitFor(INFINITE);
    FreeAndNil(FDelayedEvent);
  end;
end;

procedure TSlimFixture.BeginDelayedCall;
begin
  TMonitor.Enter(Self);
  try
    Inc(FDelayedCallsInFlight);
  finally
    TMonitor.Exit(Self);
  end;
end;

procedure TSlimFixture.EndDelayedCall;
var
  MustFree: Boolean;
begin
  TMonitor.Enter(Self);
  try
    Dec(FDelayedCallsInFlight);
    MustFree := FReleasedByOwner and (FDelayedCallsInFlight = 0);
  finally
    TMonitor.Exit(Self);
  end;
  if MustFree then
  begin
    // The owner is gone, so nobody is left to receive a delayed exception
    FreeAndNil(FDelayedException);
    Free;
  end;
end;

procedure TSlimFixture.FreeByOwner;
begin
  if not DestroyInMainThread or (TThread.CurrentThread.ThreadID = MainThreadID) then
  begin
    Free;
    Exit;
  end;

  var Handover: ISlimMainThreadFree := TSlimMainThreadFree.Create(Self);
  // Queued without a thread reference: the entry must survive the releasing thread
  TThread.Queue(nil,
    procedure
    begin
      Handover.Run;
    end);
  Handover.WaitAndRaise;
end;

procedure TSlimFixture.ReleaseByOwner;
var
  InFlight: Integer;
begin
  TMonitor.Enter(Self);
  try
    FReleasedByOwner := True;
    InFlight := FDelayedCallsInFlight;
  finally
    TMonitor.Exit(Self);
  end;
  if InFlight = 0 then
    FreeByOwner
  else if Assigned(OnReleasedWhileDelayedCallInFlight) then
    OnReleasedWhileDelayedCallInFlight(Self, InFlight);
end;

{ TSlimDelayedCallGuard }

constructor TSlimDelayedCallGuard.Create(AOwner: TComponent; AFixture: TSlimFixture; const AMemberName: String);
begin
  inherited Create(AOwner);
  FMemberName := AMemberName;
  // Owner is already detached when the destructor runs during the destruction of the owner
  FOwnerName := AOwner.ClassName;
  // Armed last: the destructor of a guard whose constructor failed has no call to report as dropped
  FFixture := AFixture;
end;

destructor TSlimDelayedCallGuard.Destroy;
begin
  if Assigned(FFixture) then
  begin
    FFixture.SetDelayedException(
      ESlim.CreateFmt('The delayed call of "%s" was dropped: its owner "%s" was destroyed before the call could run',
        [FMemberName, FOwnerName]));
    FFixture.TriggerDelayedEvent;
  end;
  inherited;
end;

procedure TSlimDelayedCallGuard.Disarm;
begin
  FFixture := nil;
  Free;
end;

{ TSlimDecisionTableFixture }

procedure TSlimDecisionTableFixture.Table(AList: TSlimList);
begin

end;

/// <summary>
///   BeginTable is called once before a table is getting processed
/// </summary>
procedure TSlimDecisionTableFixture.BeginTable;
begin

end;

/// <summary>
///   This method is called before each row
/// </summary>
procedure TSlimDecisionTableFixture.Reset;
begin

end;

/// <summary>
///   EndTable is called after a table is being processed
/// </summary>
procedure TSlimDecisionTableFixture.EndTable;
begin

end;

/// <summary>
///   Execute is executed for each row after all Set* methods are executed
/// </summary>
procedure TSlimDecisionTableFixture.Execute;
begin

end;

{ TSlimDynamicDecisionTableFixture }

function TSlimDynamicDecisionTableFixture.&Get(const AFieldName: String): String;
begin

end;

procedure TSlimDynamicDecisionTableFixture.&Set(const AFieldName, AFieldValue: String);
begin

end;

{ TSlimFixtureDictionary }

constructor TSlimFixtureDictionary.Create(Ownerships: TDictionaryOwnerships; ACapacity: NativeInt);
begin
  inherited Create(Ownerships, ACapacity);
  FOwnsFixtures := doOwnsValues in Ownerships;
end;

procedure TSlimFixtureDictionary.ValueNotify(const Value: TSlimFixture; Action: TCollectionNotification);
begin
  if FOwnsFixtures and (Action = cnRemoved) and Assigned(Value) then
    Value.ReleaseByOwner
  else
    inherited;
end;

{ TSlimFixtureList }

procedure TSlimFixtureList.Notify(Ptr: Pointer; Action: TListNotification);
begin
  if OwnsObjects and (Action = lnDeleted) and (TObject(Ptr) is TSlimFixture) then
    TSlimFixture(Ptr).ReleaseByOwner
  else
    inherited;
end;

{ TScriptTableActorStack }

constructor TScriptTableActorStack.Create(AInstances: TSlimFixtureDictionary);
begin
  if not Assigned(AInstances) then
    raise ESlim.Create('AInstances is required');
  FInstances := AInstances;
  FList := TSlimFixtureList.Create(True);
end;

destructor TScriptTableActorStack.Destroy;
begin
  FList.Free;
  inherited;
end;

function TScriptTableActorStack.GetFixture: TSlimFixture;
begin
  if not FInstances.TryGetValue(TSlimConsts.ScriptTableActor, Result) then
    RaiseNoScriptTableActorInstances;
end;

procedure TScriptTableActorStack.PopFixture;
begin
  if FList.Count = 0 then
    raise ESlim.Create('No fixture on stack');
  var Fixture: TSlimFixture := FList.Extract(FList[FList.Count - 1]) as TSlimFixture;
  FInstances.AddOrSetValue(TSlimConsts.ScriptTableActor, Fixture);
end;

procedure TScriptTableActorStack.PushFixture;
begin
  if not ((FInstances.Count > 0) and FInstances.ContainsKey(TSlimConsts.ScriptTableActor)) then
    RaiseNoScriptTableActorInstances;
  var Pair := FInstances.ExtractPair(TSlimConsts.ScriptTableActor);
  FList.Add(Pair.Value);
end;

procedure TScriptTableActorStack.RaiseNoScriptTableActorInstances;
begin
  raise ESlim.CreateFmt('No fixture with name "%s" found', [TSlimConsts.ScriptTableActor]);
end;

{ TSlimFixtureResolver }

class constructor TSlimFixtureResolver.Create;
begin
  FFixtures := TClassList.Create;
end;

class destructor TSlimFixtureResolver.Destroy;
begin
  FFixtures.Free;
end;

constructor TSlimFixtureResolver.Create;
begin
  FRttiContext := TRttiContext.Create;
end;

destructor TSlimFixtureResolver.Destroy;
begin
  FRttiContext.Free;
  inherited;
end;

function TSlimFixtureResolver.GetParamValue(AParamType: TRttiType; AValueRaw: TSlimEntry): TValue;
var
  ParamClass: TClass;

  function ValueRawToString: String;
  begin
    Result := AValueRaw.ToString;
    if Assigned(FSymbolResolveFunc) then
      Result := FSymbolResolveFunc(Result);
  end;

  function TryValueRawToObject(out AObject: TObject): Boolean;
  begin
    Result := Assigned(FSymbolObjectFunc);
    if Result then
    begin
      // The class check runs inside the symbol dictionary, under its lock: a symbol that holds a
      // destroyed component is already cleared there, so a dead pointer is never dereferenced.
      AObject := FSymbolObjectFunc(AValueRaw.ToString, ParamClass);
      Result := Assigned(AObject);
    end;
  end;

begin
  var ParamTypeKind: TTypeKind := AParamType.TypeKind;
  ParamClass := nil;
  Result := nil;

  case ParamTypeKind of
    tkInteger:
      Result := StrToInt(ValueRawToString);
    tkEnumeration:
    begin
      var EnumStr: String := ValueRawToString;
      if SameText(EnumStr, 'true') then
        Result := true
      else if SameText(EnumStr, 'false') then
        Result := false
      else
        Result := EnumStr;
    end;
    tkInt64:
      Result := StrToInt64(ValueRawToString);
    tkFloat:
      Result := StrToFloat(ValueRawToString, TFormatSettings.Invariant);
    tkClass:
    begin
      ParamClass := AParamType.AsInstance.MetaclassType;
      var ParamObject: TObject := nil;
      if (AValueRaw is TSlimList) and (ParamClass.InheritsFrom(TSlimList)) then
        Result := AValueRaw
      else if TryValueRawToObject(ParamObject) then
        Result := ParamObject
      else
        Result := nil;
    end;
    tkString,
    tkUString:
      Result := ValueRawToString;
  end;
end;

function TSlimFixtureResolver.GetRttiInstanceTypeFromInstance(Instance: TObject): TRttiInstanceType;
var
  RttiType: TRttiType;
begin
  RttiType := FRttiContext.GetType(Instance.ClassInfo);
  Result := RttiType as TRttiInstanceType;
end;

class procedure TSlimFixtureResolver.RegisterFixture(AFixtureClass: TSlimFixtureClass);
begin
  FFixtures.Add(AFixtureClass);
end;

/// <summary>
///   Try to find a fixture class by name
/// </summary>
/// <remarks>
///   Example:
///   <code>
///     [SlimFixture('Division', 'eg')]
///     TSlimDivisionFixture = class(TSlimFixture)...
///   </code>
///   A fixture can be found by the following namings:
///   - By the name of the SlimFixtureAttribute
///     For the upper example: "Division"
///   - By the combined namespace with the name of the SlimFixtureAttribute separated by "."
///     For the upper example: "eg.Division"
///   - By the class name of the fixture class
///     For the upper example: "TSlimDivisionFixture"
/// </remarks>
function TSlimFixtureResolver.TryGetSlimFixture(const AFixtureName: String; AImportedNamespaces: TStrings; out AClassType: TRttiInstanceType): Boolean;
var
  Attribute  : TCustomAttribute;
  LType      : TRttiType;
  FixtureAttr: SlimFixtureAttribute;
  HasImport  : Boolean;
begin
  HasImport := Assigned(AImportedNamespaces) and (AImportedNamespaces.Count > 0);

  for var LoopClassType: TClass in FFixtures do
  begin
    var FixtureClassType: TSlimFixtureClass := TSlimFixtureClass(LoopClassType);
    LType := FRttiContext.GetType(FixtureClassType);
    if not LType.IsInstance then
      Continue;

    AClassType := LType.AsInstance;
    for Attribute in AClassType.GetAttributes do
    begin
      if (Attribute.ClassType <> SlimFixtureAttribute) then
        Continue;

      FixtureAttr := SlimFixtureAttribute(Attribute);

      // Priority 1: Match by class name (e.g., "TMyFixture")
      if AClassType.MetaclassType.ClassNameIs(AFixtureName) then
        Exit(true);

      // Priority 2: Match by fully qualified name (e.g., "eg.Division")
      if (FixtureAttr.Namespace <> '') and SameText(FixtureAttr.Namespace + '.' + FixtureAttr.Name, AFixtureName) then
        Exit(true);

      if HasImport then
      begin
        // Priority 3 (with import): Match fixture simple name within imported namespaces
        for var Namespace in AImportedNamespaces do
        begin
          if SameText(Namespace, FixtureAttr.Namespace) and SameText(AFixtureName, FixtureAttr.Name) then
            Exit(True);
        end;
      end
      else // No import
      begin
        // Priority 3 (no import): Match fixture by simple name.
        if SameText(FixtureAttr.Name, AFixtureName) then
           Exit(true);
      end;
    end;
  end;

  Result := false;
  AClassType := nil;
end;

/// <param name="AName">If empty, looks for a constructor</param>
function TSlimFixtureResolver.TryGetSlimMethod(AInstance: TRttiInstanceType; const AName: String; ARawStmt: TSlimList; AArgStartIndex: Integer; out ASlimMethod: TRttiMethod; out AInvokeArgs: TArray<TValue>): Boolean;
var
  ArgsCount        : Integer;
  CheckMethod      : TRttiMethod;
  CheckMethodParams: TArray<TRttiParameter>;
  HasArgs          : Boolean;
  NameIsEmpty      : Boolean;

  function CheckMethodNameMatch: Boolean;
  begin
    Result :=
      (NameIsEmpty and CheckMethod.IsConstructor) or
      (not NameIsEmpty and SameText(AName, CheckMethod.Name));
  end;

  function CheckMethodParamsMatch: Boolean;
  begin
    CheckMethodParams := CheckMethod.GetParameters;
    var ParametersCount: Integer := Length(CheckMethodParams);
    Result :=
      (HasArgs and (ArgsCount = ParametersCount)) or
      (not HasArgs and (ParametersCount = 0));
  end;

begin
  NameIsEmpty := AName = '';
  HasArgs := AArgStartIndex > 0;
  if HasArgs then
    ArgsCount := ARawStmt.Count - AArgStartIndex;

  for CheckMethod in AInstance.GetMethods do
  begin
    if not (CheckMethodNameMatch and CheckMethodParamsMatch) then
      Continue;
    if HasArgs then
    begin
      SetLength(AInvokeArgs, ArgsCount);
      for var ArgLoop := 0 to ArgsCount - 1 do
      begin
        var ArgRawIndex: Integer := AArgStartIndex + ArgLoop;
        var CurValue: TValue := GetParamValue(CheckMethodParams[ArgLoop].ParamType, ARawStmt[ArgRawIndex]);
        AInvokeArgs[ArgLoop] := CurValue;
      end;
    end
    else
      AInvokeArgs := nil;
    ASlimMethod := CheckMethod;
    Exit(true);
  end;

  Result := false;
end;

function TSlimFixtureResolver.TryGetSlimProperty(AInstance: TRttiInstanceType; const AName: String; ARawStmt: TSlimList; AArgStartIndex: Integer; out ASlimProperty: TRttiProperty; out AInvokeArg: TValue): Boolean;
var
  ArgsCount     : Integer;
  CheckProperty : TRttiProperty;
  HasArgs       : Boolean;
  RequestedRead : Boolean;
  RequestedWrite: Boolean;

  function CheckPropertyNameMatch: Boolean;
  var
    LName: String;
  begin
    LName := AName;
    Result := SameText(LName, CheckProperty.Name);
    if
      not Result and
      (
        (RequestedWrite and LName.StartsWith('set', True)) or
        (RequestedRead and LName.StartsWith('get', True))
      ) then
    begin
      LName := Copy(LName, 4);
      Result := SameText(LName, CheckProperty.Name);
    end;
  end;

  function CheckPropertyAccess: Boolean;
  begin
    Result :=
      (RequestedRead and CheckProperty.IsReadable) or
      (RequestedWrite and CheckProperty.IsWritable);
  end;

begin
  if String.IsNullOrWhiteSpace(AName) then
    Exit(False);

  HasArgs := AArgStartIndex > 0;
  if HasArgs then
    ArgsCount := ARawStmt.Count - AArgStartIndex
  else
    ArgsCount := 0;

  RequestedRead := not HasArgs;
  RequestedWrite := HasArgs and (ArgsCount = 1);

  if not (RequestedRead or RequestedWrite) then
    Exit(False);

  for CheckProperty in AInstance.GetProperties do
  begin
    if not (CheckPropertyNameMatch and CheckPropertyAccess) then
      Continue;
    if HasArgs then
      AInvokeArg := GetParamValue(CheckProperty.PropertyType, ARawStmt[AArgStartIndex])
    else
      AInvokeArg := TSlimConsts.VoidResponse;
    ASlimProperty := CheckProperty;
    Exit(true);
  end;

  Result := false;
end;

end.
