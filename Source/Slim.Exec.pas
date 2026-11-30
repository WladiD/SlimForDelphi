// ======================================================================
// Copyright (c) 2026 Waldemar Derr. All rights reserved.
//
// Licensed under the MIT license. See included LICENSE file for details.
// ======================================================================

unit Slim.Exec;

interface

uses

  System.Classes,
  System.Contnrs,
  System.Generics.Collections,
  System.Rtti,
  System.SyncObjs,
  System.SysUtils,
  System.TypInfo,

  WDDT.DelayedMethod,

  Slim.Common,
  Slim.Fixture,
  Slim.List,
  Slim.Logger,
  Slim.Symbol;

type

  TSlimInstruction = (
    siUndefined,
    siImport,        // [<id>, import, <path>]
    siMake,          // [<id>, make, <instance>, <class>, <arg>...]
    siCall,          // [<id>, call, <instance>, <function>, <arg>...]
    siCallAndAssign, // [<id>, callAndAssign, <symbol>, <instance>, <function>, <arg>...]
    siAssign);       // [<id>, assign, <symbol>, <value>]

  TSlimStatementContext = class
  public type
    TContextMember = (cmInstances, cmLibInstances, cmResolver, cmSymbols, cmImportedNamespaces);
    TContextMembers = set of TContextMember;
  private
    FOwnedMembers: TContextMembers;
    FInstances   : TSlimFixtureDictionary;
    FLibInstances: TObjectList;
    FResolver    : TSlimFixtureResolver;
    FSymbols     : TSlimSymbolDictionary;
    FImportedNamespaces: TStringList;
  public
    destructor Destroy; override;
    procedure Clear;
    procedure InitAllMembers;
    procedure InitMembers(AContextMembers: TContextMembers);
    procedure SetInstances(AInstances: TSlimFixtureDictionary; AOwnIt: Boolean);
  public
    property ImportedNamespaces: TStringList read FImportedNamespaces;
    property LibInstances: TObjectList read FLibInstances;
    property Resolver: TSlimFixtureResolver read FResolver;
    property Symbols: TSlimSymbolDictionary read FSymbols;
    property Instances: TSlimFixtureDictionary read FInstances;
  end;

  TSlimStatement = class
  strict private
    FContext: TSlimStatementContext;
    FRawStmt: TSlimList;
  protected
    FArgStartIndex: Integer;
    FExceptionReported: Boolean;
    function GetRawStmtString(AIndex: Integer): String;
    function HasRawArguments(out AStartIndex: Integer): Boolean;
    property Context: TSlimStatementContext read FContext;
    property RawStmt: TSlimList read FRawStmt;
  protected
    function ResponseException(AExceptClass: ExceptClass; const AMessage: String): TSlimList;
    function ResponseOk: TSlimList;
    function ResponseString(const AValue: String): TSlimList;
    function ResponseValue(const AValue: TValue): TSlimList;
  public
    constructor Create(ARawStmt: TSlimList; AContext: TSlimStatementContext); virtual;
    function Execute: TSlimList; virtual;
    /// <summary>
    ///   True, if the exception Execute ended with was already handed to
    ///   TSlimFixture.OnUnexpectedException, in the thread that raised it.
    /// </summary>
    property ExceptionReported: Boolean read FExceptionReported;
    property IdParam: String index 0 read GetRawStmtString;
  end;

  TSlimStatementClass = class of TSlimStatement;

  TSlimStmtImport = class(TSlimStatement)
  public
    function Execute: TSlimList; override;
    property PathParam: String index 2 read GetRawStmtString;
  end;

  TSlimStmtMake = class(TSlimStatement)
  public
    constructor Create(ARawStmt: TSlimList; AContext: TSlimStatementContext); override;
    function Execute: TSlimList; override;
    property InstanceParam: String index 2 read GetRawStmtString;
    property ClassParam: String index 3 read GetRawStmtString;
  end;

  TSlimStmtCallBase = class(TSlimStatement)
  protected
    type
    TFalseReasonGetInstanceAndMember = (
      frUndefined,
      frNoInstanceFound,
      frNoMemberFound);
    function ExecuteInternal(out ASlimMember: TRttiMember; out AInvokeArgs: TArray<TValue>): TValue;
    function ExecuteMember(AInstance: TObject; AMember: TRttiMember; AInvokeArgs: TArray<TValue>): TValue;
    function ExecuteSynchronized(AFixtureInstance: TSlimFixture; AInstance: TObject; ASlimMember: TRttiMember; const AInvokeArgs: TArray<TValue>; var AExecuted: Boolean): TValue;
    function GetFunctionParam: String; virtual; abstract;
    function GetInstanceParam: String; virtual; abstract;
    function ResponseExecute(ASlimMember: TRttiMember; const AMemberResult: TValue): TSlimList;
    function TryGetInstanceAndMember(out AFixtureInstance: TSlimFixture; out AInstance: TObject; out ASlimMember: TRttiMember; out AInvokeArgs: TArray<TValue>; out AFalseReason: TFalseReasonGetInstanceAndMember): Boolean;
    function TryGetMember(AInstance: TObject; out ASlimMember: TRttiMember; out AInvokeArgs: TArray<TValue>): Boolean;
  public
    property InstanceParam: String read GetInstanceParam;
    property FunctionParam: String read GetFunctionParam;
  end;

  TSlimStmtCall = class(TSlimStmtCallBase)
  protected
    function GetFunctionParam: String; override;
    function GetInstanceParam: String; override;
  public
    constructor Create(ARawStmt: TSlimList; AContext: TSlimStatementContext); override;
    function Execute: TSlimList; override;
  end;

  TSlimStmtCallAndAssign = class(TSlimStmtCallBase)
  protected
    function GetFunctionParam: String; override;
    function GetInstanceParam: String; override;
  public
    constructor Create(ARawStmt: TSlimList; AContext: TSlimStatementContext); override;
    function Execute: TSlimList; override;
    property SymbolParam: String index 2 read GetRawStmtString;
  end;

  TSlimStmtAssign = class(TSlimStatement)
  public
    function Execute: TSlimList; override;
    property SymbolParam: String index 2 read GetRawStmtString;
    property ValueParam: String index 3 read GetRawStmtString;
  end;

  TSlimExecutor = class(TObject, IInterface)
  strict private
    function QueryInterface(const IID: TGUID; out Obj): HResult; stdcall;
    function _AddRef: Integer; stdcall;
    function _Release: Integer; stdcall;
  protected
    FContext        : TSlimStatementContext;
    FLogger         : ISlimLogger;
    FManageInstances: Boolean;
    FStopExecute    : Boolean;
    function ExecuteStmt(ARawStmt: TSlimList; AContext: TSlimStatementContext): TSlimList;
  public
    constructor Create(AContext: TSlimStatementContext); virtual;
    destructor  Destroy; override;
    function Execute(ARawStmts: TSlimList): TSlimList; virtual;
    property Logger: ISlimLogger read FLogger write FLogger;
    property ManageInstances: Boolean read FManageInstances write FManageInstances;
  end;

function StringToSlimInstruction(const AValue: String): TSlimInstruction;
function SlimInstructionToStatementClass(AInstruction: TSlimInstruction): TSlimStatementClass;

implementation

type
  TSlimFixtureAccess = class(TSlimFixture);

  /// <summary>
  ///   Watches over a scheduled delayed call. The call lives in a TDelayedMethod owned by the
  ///   DelayedOwner of the fixture: if that owner is destroyed before the call ran, the guard dies
  ///   with it and wakes the waiting executor thread with an exception, instead of leaving it in
  ///   WaitForDelayedEvent forever. The delayed call disarms the guard when it starts.
  /// </summary>
  TSlimDelayedCallGuard = class(TComponent)
  private
    FFixture   : TSlimFixture;
    FMemberName: String;
    FOwnerName : String;
  public
    constructor Create(AOwner: TComponent; AFixture: TSlimFixture; const AMemberName: String); reintroduce;
    destructor Destroy; override;
    procedure Disarm;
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
    TSlimFixtureAccess(FFixture).SetDelayedException(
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

function StringToSlimInstruction(const AValue: String): TSlimInstruction;
begin
  if SameText(AValue, 'call') then
    Result := siCall
  else if SameText(AValue, 'make') then
    Result := siMake
  else if SameText(AValue, 'callAndAssign') then
    Result := siCallAndAssign
  else if SameText(AValue, 'assign') then
    Result := siAssign
  else if SameText(AValue, 'import') then
    Result := siImport
  else
    Result := siUndefined;
end;

function SlimInstructionToStatementClass(AInstruction: TSlimInstruction): TSlimStatementClass;
const
  InstructionClassMap: Array [TSlimInstruction] of TSlimStatementClass = (
    { siUndefined     } TSlimStatement,
    { siImport        } TSlimStmtImport,
    { siMake          } TSlimStmtMake,
    { siCall          } TSlimStmtCall,
    { siCallAndAssign } TSlimStmtCallAndAssign,
    { siAssign        } TSlimStmtAssign);
begin
  Result := InstructionClassMap[AInstruction];
end;

{ TSlimStatementContext }

destructor TSlimStatementContext.Destroy;
begin
  if cmInstances in FOwnedMembers then
    FreeAndNil(FInstances);
  if cmLibInstances in FOwnedMembers then
    FreeAndNil(LibInstances);
  if cmResolver in FOwnedMembers then
    FreeAndNil(Resolver);
  if cmSymbols in FOwnedMembers then
    FreeAndNil(Symbols);
  if cmImportedNamespaces in FOwnedMembers then
    FreeAndNil(FImportedNamespaces);
  FOwnedMembers := [];
  inherited;
end;

procedure TSlimStatementContext.Clear;
begin
  FSymbols.Clear;
  FInstances.Clear;
  FImportedNamespaces.Clear;
end;

procedure TSlimStatementContext.InitAllMembers;
begin
  InitMembers([cmInstances..cmImportedNamespaces]);
end;

procedure TSlimStatementContext.InitMembers(AContextMembers: TContextMembers);
begin
  if not Assigned(FInstances) and (cmInstances in AContextMembers) then
  begin
    FInstances := TSlimFixtureDictionary.Create([doOwnsValues]);
    Include(FOwnedMembers, cmInstances);
  end;

  if not Assigned(FLibInstances) and (cmLibInstances in AContextMembers) then
  begin
    FLibInstances := TSlimFixtureList.Create(True);
    Include(FOwnedMembers, cmLibInstances);
  end;

  // Actors: The stack of library objects should be initialized with an instance of a class with
  //         the following 3 methods:
  //         getFixture, pushFixture and popFixture
  if Assigned(FInstances) and Assigned(FLibInstances) and (FLibInstances.Count = 0) then
    FLibInstances.Add(TScriptTableActorStack.Create(FInstances));

  if not Assigned(FResolver) and (cmResolver in AContextMembers) then
  begin
    FResolver := TSlimFixtureResolver.Create;
    Include(FOwnedMembers, cmResolver);
  end;

  if not Assigned(FSymbols) and (cmSymbols in AContextMembers) then
  begin
    FSymbols := TSlimSymbolDictionary.Create;
    Include(FOwnedMembers, cmSymbols);
  end;

  if not Assigned(FImportedNamespaces) and (cmImportedNamespaces in AContextMembers) then
  begin
    FImportedNamespaces := TStringList.Create;
    Include(FOwnedMembers, cmImportedNamespaces);
  end;

  if Assigned(FResolver) and Assigned(FSymbols) then
  begin
    if not Assigned(FResolver.SymbolResolveFunc) then
      FResolver.SymbolResolveFunc := FSymbols.EvalSymbols;
    if not Assigned(FResolver.SymbolObjectFunc) then
      FResolver.SymbolObjectFunc := FSymbols.SymbolObjectAs;
  end;
end;

procedure TSlimStatementContext.SetInstances(AInstances: TSlimFixtureDictionary; AOwnIt: Boolean);
begin
  if cmInstances in FOwnedMembers then
    FInstances.Free;
  FInstances := AInstances;

  if Assigned(Instances) and Assigned(LibInstances) then
  begin
    if (LibInstances.Count > 0) and (LibInstances[0] is TScriptTableActorStack) then
      TScriptTableActorStack(LibInstances[0]).Instances := Instances
    else if LibInstances.Count = 0 then
      FLibInstances.Add(TScriptTableActorStack.Create(FInstances))
    else if (LibInstances.Count > 0) and not (LibInstances[0] is TScriptTableActorStack) then
      FLibInstances.Insert(0, TScriptTableActorStack.Create(FInstances));
  end;

  if AOwnIt then
    Include(FOwnedMembers, cmInstances)
  else
    Exclude(FOwnedMembers, cmInstances);
end;

{ TSlimStatement }

constructor TSlimStatement.Create(ARawStmt: TSlimList; AContext: TSlimStatementContext);
begin
  FRawStmt := ARawStmt;
  FContext := AContext;
  FArgStartIndex := -1;
end;

function TSlimStatement.GetRawStmtString(AIndex: Integer): String;
begin
  if (AIndex < FRawStmt.Count) and (FRawStmt[AIndex] is TSlimString) then
    Result := FRawStmt[AIndex].ToString
  else
    Result := '';
end;

function TSlimStatement.HasRawArguments(out AStartIndex: Integer): Boolean;
begin
  Result := RawStmt.Count > FArgStartIndex;
  if Result then
    AStartIndex := FArgStartIndex;
end;

function TSlimStatement.ResponseException(AExceptClass: ExceptClass; const AMessage: String): TSlimList;
var
  LExceptMessage: String;
begin
  if AExceptClass.InheritsFrom(ESlimStandardException) then
    LExceptMessage := AMessage
  else
    LExceptMessage :=Format('%s:%s: %s', [TSlimConsts.ExceptionResponse, AExceptClass.ClassName, AMessage]);

  Result := SlimList([IdParam, LExceptMessage]);
end;

function TSlimStatement.ResponseOk: TSlimList;
begin
  Result := SlimList([IdParam, 'OK']);
end;

function TSlimStatement.ResponseString(const AValue: String): TSlimList;
begin
  Result := SlimList([IdParam, AValue]);
end;

function TSlimStatement.ResponseValue(const AValue: TValue): TSlimList;
var
  ValueStr: String;
begin
  if AValue.IsInstanceOf(TSlimList) then
    Exit(AValue.AsObject as TSlimList);
  case AValue.Kind of
    tkFloat:
    begin
      ValueStr := FloatToStr(AValue.AsExtended, TFormatSettings.Invariant);
      if not ValueStr.Contains('.') then
        ValueStr := ValueStr + '.0'; // Java needs this for truncated floats
    end;
  else
    ValueStr := AValue.ToString;
    if AValue.TypeInfo = System.TypeInfo(Boolean) then
      ValueStr := LowerCase(ValueStr);
  end;
  Result := SlimList([IdParam, ValueStr]);
end;

function TSlimStatement.Execute: TSlimList;
begin
  Result := nil;
end;

{ TSlimStmtImport }

function TSlimStmtImport.Execute: TSlimList;
begin
  if Context.ImportedNamespaces.IndexOf(PathParam) < 0 then
    Context.ImportedNamespaces.Add(PathParam);
  Result := ResponseOk;
end;

{ TSlimStmtMake }

constructor TSlimStmtMake.Create(ARawStmt: TSlimList; AContext: TSlimStatementContext);
begin
  inherited;
  FArgStartIndex := 4;
end;

function TSlimStmtMake.Execute: TSlimList;
var
  ArgStartIndex: Integer;
  FixtureClass : TRttiInstanceType;
  Instance     : TSlimFixture;
  InstanceValue: TValue;
  InvokeArgs   : TArray<TValue>;
  SlimMethod   : TRttiMethod;
begin
  if not Context.Resolver.TryGetSlimFixture(ClassParam, Context.ImportedNamespaces, FixtureClass) then
    raise ESlimNoClass.Create(ClassParam);

  if not HasRawArguments(ArgStartIndex) then
    ArgStartIndex := -1;

  if not Context.Resolver.TryGetSlimMethod(FixtureClass, '', RawStmt, ArgStartIndex,
    SlimMethod, InvokeArgs) then
    raise ESlimNoConstructor.Create(ClassParam);

  try
    InstanceValue := SlimMethod.Invoke(FixtureClass.MetaclassType, InvokeArgs);
  except
    on E: Exception do
    begin
      // The standard exception that takes its place keeps the message only
      TSlimFixtureAccess.ReportUnexpectedException(E);
      raise ESlimCouldNotInvokeConstructor.Create(ClassParam + ': ' + E.Message);
    end;
  end;

  Instance := TSlimFixture(InstanceValue.AsObject);
  if InstanceParam.StartsWith('library', True) then
    Context.LibInstances.Add(Instance)
  else
    Context.Instances.AddOrSetValue(InstanceParam, Instance);
  Result := ResponseOk;
end;

{ TSlimStmtCallBase }

function TSlimStmtCallBase.ExecuteInternal(out ASlimMember: TRttiMember; out AInvokeArgs: TArray<TValue>): TValue;
var
  Executed       : Boolean;
  FalseReason    : TFalseReasonGetInstanceAndMember;
  FixtureInstance: TSlimFixture;
  Instance       : TObject;
begin
  if not TryGetInstanceAndMember(FixtureInstance, Instance, ASlimMember, AInvokeArgs, FalseReason) then
  begin
    Instance := nil;
    ASlimMember := nil;

    case FalseReason of
      frNoInstanceFound:
        raise ESlimNoInstance.Create(InstanceParam);
      frNoMemberFound:
        raise ESlimNoMethodInClass.Create(FunctionParam);
    end;
    Exit(nil);
  end;

  Executed := false;

  if TThread.CurrentThread.ThreadID <> MainThreadID then
    Result := ExecuteSynchronized(FixtureInstance, Instance, ASlimMember, AInvokeArgs, Executed);

  if not Executed then
    Result := ExecuteMember(Instance, ASlimMember, AInvokeArgs);
end;

function TSlimStmtCallBase.ExecuteMember(AInstance: TObject; AMember: TRttiMember; AInvokeArgs: TArray<TValue>): TValue;
begin
  if AMember is TRttiMethod then
    Result := TRttiMethod(AMember).Invoke(AInstance, AInvokeArgs)
  else if AMember is TRttiProperty then
  begin
    case Length(AInvokeArgs) of
      0:
      begin
        Result := TRttiProperty(AMember).GetValue(AInstance);
      end;
      1:
      begin
        TRttiProperty(AMember).SetValue(AInstance, AInvokeArgs[0]);
        Result := TSlimConsts.VoidResponse;
      end;
    end;
  end;
end;

function TSlimStmtCallBase.ExecuteSynchronized(AFixtureInstance: TSlimFixture; AInstance: TObject; ASlimMember: TRttiMember; const AInvokeArgs: TArray<TValue>; var AExecuted: Boolean): TValue;
var
  CatchedExceptClass: ExceptClass;
  ExceptMessage     : String;
  SyncResult        : TValue;

  procedure HandleSyncException;
  begin
    if CatchedExceptClass.InheritsFrom(ESlimControlFlow) then
      raise CatchedExceptClass.Create(ExceptMessage);
  end;

  function GetSyncMode: TSyncMode;
  begin
    var SyncAttrCustom: TCustomAttribute := ASlimMember.GetAttribute(SlimMemberSyncModeAttribute);
    if Assigned(SyncAttrCustom) then
      Result := SlimMemberSyncModeAttribute(SyncAttrCustom).SyncMode
    else
      Result := AFixtureInstance.SyncMode(ASlimMember);
  end;

begin
  var SyncMode: TSyncMode := GetSyncMode;
  CatchedExceptClass := nil;
  SyncResult := TValue.Empty;

  if SyncMode = smSynchronized then
  begin
    TThread.Synchronize(TThread.Current,
      procedure
      begin
        try
          SyncResult := ExecuteMember(AInstance, ASlimMember, AInvokeArgs);
        except
          on E: Exception do
          begin
            // Only class and message leave the main thread
            TSlimFixtureAccess.ReportUnexpectedException(E);
            CatchedExceptClass := ExceptClass(E.ClassType);
            ExceptMessage := E.Message;
          end;
        end;
      end);

    AExecuted := true;

    if Assigned(CatchedExceptClass) then
    begin
      HandleSyncException;
      Result := ResponseException(CatchedExceptClass, ExceptMessage);
    end
    else
      Result := SyncResult;
  end
  else if SyncMode in [smSynchronizedAndDelayed, smSynchronizedAndDelayedManual] then
  begin
    TThread.Synchronize(TThread.Current,
      procedure
      var
        Guard: TSlimDelayedCallGuard;
        Info : TDelayedInfo;
      begin
        try
          if not AFixtureInstance.HasDelayedInfo(ASlimMember, Info) then
            raise Exception.CreateFmt('%s.HasDelayedInfo for the method "%s" not defined', [AInstance.ClassName, ASlimMember.Name]);
          // An override may take the owner from the state of the application, like the focused
          // form, and come back empty. Without an owner the call cannot be scheduled.
          if not Assigned(Info.Owner) then
            raise Exception.CreateFmt('%s.HasDelayedInfo for the method "%s" names no owner for the delayed call', [AInstance.ClassName, ASlimMember.Name]);
          AFixtureInstance.InitDelayedEvent;

          Guard := TSlimDelayedCallGuard.Create(Info.Owner, AFixtureInstance, ASlimMember.Name);
          try
            TDelayedMethod.Execute(
              procedure
              begin
                Guard.Disarm;
                // From here on the fixture outlives this call, even if its owner lets go meanwhile
                TSlimFixtureAccess(AFixtureInstance).BeginDelayedCall;
                try
                  // The trigger must not depend on Info.Owner. It fires at the next pass of the
                  // message loop: inside a modal dialog opened by the member, or after the call.
                  if not Info.ManualDelayedEvent then
                    TThread.ForceQueue(nil,
                      procedure
                      begin
                        AFixtureInstance.TriggerDelayedEvent;
                      end);

                  try
                    SyncResult := ExecuteMember(AInstance, ASlimMember, AInvokeArgs);
                  except
                    on E: Exception do
                    begin
                      // SetDelayedException reports the exception, as this is its handler
                      TSlimFixtureAccess(AFixtureInstance).SetDelayedException(Exception(AcquireExceptionObject));
                      if Info.ManualDelayedEvent then
                        AFixtureInstance.TriggerDelayedEvent;
                    end;
                  end;
                finally
                  TSlimFixtureAccess(AFixtureInstance).EndDelayedCall;
                end;
              end, Info.Owner);
          except
            Guard.Disarm;
            raise;
          end;
        except
          on E: Exception do
          begin
            TSlimFixtureAccess.ReportUnexpectedException(E);
            CatchedExceptClass := ExceptClass(E.ClassType);
            ExceptMessage := E.Message;
          end;
        end;
      end);

    AExecuted := true;

    if Assigned(CatchedExceptClass) then
    begin
      HandleSyncException;
      Exit(ResponseException(CatchedExceptClass, ExceptMessage));
    end;

    AFixtureInstance.WaitForDelayedEvent;
    // A delayed exception reported at its origin must not be reported again from this thread
    FExceptionReported := TSlimFixtureAccess(AFixtureInstance).DelayedExceptionReported;
    TSlimFixtureAccess(AFixtureInstance).CheckAndRaiseDelayedException;
    Result := SyncResult;
  end;
end;

function TSlimStmtCallBase.ResponseExecute(ASlimMember: TRttiMember; const AMemberResult: TValue): TSlimList;
var
  SlimMethod  : TRttiMethod absolute ASlimMember;
  SlimProperty: TRttiProperty absolute ASlimMember;
begin
  Result := nil;
  if ASlimMember is TRttiMethod then
  begin
    if AMemberResult.IsInstanceOf(TSlimList) then
      Result := AMemberResult.AsObject as TSlimList
    else if SlimMethod.MethodKind = mkProcedure then
      Result := ResponseString(TSlimConsts.VoidResponse)
    else
      Result := ResponseValue(AMemberResult);
  end
  else if ASlimMember is TRttiProperty then
  begin
    Result := ResponseValue(AMemberResult);
  end;
end;

function TSlimStmtCallBase.TryGetInstanceAndMember(out AFixtureInstance: TSlimFixture; out AInstance: TObject; out ASlimMember: TRttiMember; out AInvokeArgs: TArray<TValue>; out AFalseReason: TFalseReasonGetInstanceAndMember): Boolean;
var
  InstanceFound: Boolean;
  MemberFound  : Boolean;

  function TryGetFromInstances: Boolean;
  begin
    InstanceFound := Context.Instances.TryGetValue(InstanceParam, AFixtureInstance);
    Result := InstanceFound;
    if Result then
    begin
      MemberFound := TryGetMember(AFixtureInstance, ASlimMember, AInvokeArgs);
      Result := MemberFound;
      if MemberFound then
        AInstance := AFixtureInstance;
    end;
  end;

  function TryGetFromSystemUnderTest: Boolean;
  var
    Sut: TObject;
  begin
    Result := InstanceFound;
    if Result then
    begin
      Sut := AFixtureInstance.SystemUnderTest;
      Result := Assigned(Sut) and TryGetMember(Sut, ASlimMember, AInvokeArgs);
      if Result then
        AInstance := Sut;
    end;
  end;

  function TryGetFromLibInstances: Boolean;
  begin
    for var Loop: Integer := Context.LibInstances.Count - 1 downto 0 do
    begin
      AFixtureInstance := Context.LibInstances[Loop] as TSlimFixture;
      if TryGetMember(AFixtureInstance, ASlimMember, AInvokeArgs) then
      begin
        AInstance := AFixtureInstance;
        Exit(True);
      end
      else if TryGetFromSystemUnderTest then
        Exit(True);
    end;
    Result := False;
  end;

begin
  AFixtureInstance := nil;
  InstanceFound := False;
  MemberFound := False;
  Result :=
    TryGetFromInstances or
    TryGetFromSystemUnderTest or
    TryGetFromLibInstances;
  if not Result then
  begin
    if not InstanceFound then
      AFalseReason := frNoInstanceFound
    else if not MemberFound then
      AFalseReason := frNoMemberFound
    else
      AFalseReason := frUndefined;
  end;
end;

function TSlimStmtCallBase.TryGetMember(AInstance: TObject; out ASlimMember: TRttiMember; out AInvokeArgs: TArray<TValue>): Boolean;
var
  ArgStartIndex: Integer;
  RttiClass    : TRttiInstanceType;
  SlimMethod   : TRttiMethod;
  SlimProperty : TRttiProperty;
begin
  if not HasRawArguments(ArgStartIndex) then
    ArgStartIndex := -1;
  RttiClass := Context.Resolver.GetRttiInstanceTypeFromInstance(AInstance);
  Result := Context.Resolver.TryGetSlimMethod(RttiClass, FunctionParam, RawStmt, ArgStartIndex,
    SlimMethod, AInvokeArgs);
  if Result then
  begin
    ASlimMember := SlimMethod;
  end
  else
  begin
    var InvokeArg: TValue := nil;
    Result := Context.Resolver.TryGetSlimProperty(RttiClass, FunctionParam, RawStmt, ArgStartIndex,
      SlimProperty, InvokeArg);
    if Result then
    begin
      ASlimMember := SlimProperty;
      if InvokeArg.ToString = TSlimConsts.VoidResponse then
        AInvokeArgs := nil
      else
      begin
        SetLength(AInvokeArgs, 1);
        AInvokeArgs[0] := InvokeArg;
      end;
    end;
  end;
end;

{ TSlimStmtCall }

constructor TSlimStmtCall.Create(ARawStmt: TSlimList; AContext: TSlimStatementContext);
begin
  inherited;
  FArgStartIndex := 4;
end;

function TSlimStmtCall.Execute: TSlimList;
var
  InvokeArgs  : TArray<TValue>;
  MemberResult: TValue;
  SlimMember  : TRttiMember;
begin
  MemberResult := ExecuteInternal(SlimMember, InvokeArgs);
  Result := ResponseExecute(SlimMember, MemberResult);
end;

function TSlimStmtCall.GetFunctionParam: String;
begin
  Result := GetRawStmtString(3);
end;

function TSlimStmtCall.GetInstanceParam: String;
begin
  Result := GetRawStmtString(2);
end;

{ TSlimStmtCallAndAssign }

constructor TSlimStmtCallAndAssign.Create(ARawStmt: TSlimList; AContext: TSlimStatementContext);
begin
  inherited;
  FArgStartIndex := 5;
end;

function TSlimStmtCallAndAssign.Execute: TSlimList;
var
  InvokeArgs  : TArray<TValue>;
  MemberResult: TValue;
  SlimMember  : TRttiMember;
begin
  MemberResult := ExecuteInternal(SlimMember, InvokeArgs);
  Context.Symbols.SetSymbol(SymbolParam, MemberResult);
  Result := ResponseExecute(SlimMember, MemberResult);
end;

function TSlimStmtCallAndAssign.GetFunctionParam: String;
begin
  Result := GetRawStmtString(4);
end;

function TSlimStmtCallAndAssign.GetInstanceParam: String;
begin
  Result := GetRawStmtString(3);
end;

{ TSlimStmtAssign }

function TSlimStmtAssign.Execute: TSlimList;
begin
  Context.Symbols.SetSymbol(SymbolParam, ValueParam);
  Result := ResponseOk;
end;

{ TSlimExecutor }

constructor TSlimExecutor.Create(AContext: TSlimStatementContext);
begin
  inherited Create;
  FContext := AContext;
  FManageInstances := True;
end;

destructor TSlimExecutor.Destroy;
begin
  FContext.Clear;
  inherited Destroy;
end;

function TSlimExecutor.QueryInterface(const IID: TGUID; out Obj): HResult;
begin
  if GetInterface(IID, Obj) then
    Result := 0
  else
    Result := E_NOINTERFACE;
end;

function TSlimExecutor._AddRef: Integer;
begin
  Result := -1;
end;

function TSlimExecutor._Release: Integer;
begin
  Result := -1;
end;

function TSlimExecutor.ExecuteStmt(ARawStmt: TSlimList; AContext: TSlimStatementContext): TSlimList;
var
  Instr    : TSlimInstruction;
  InstrStr : String;
  Stmt     : TSlimStatement;
  StmtClass: TSlimStatementClass;
begin
  InstrStr := ARawStmt[1].ToString;
  Instr := StringToSlimInstruction(InstrStr);
  StmtClass := SlimInstructionToStatementClass(Instr);
  Stmt := StmtClass.Create(ARawStmt, AContext);
  try
    try
      Result := Stmt.Execute;
    except
      on E: ESlimControlFlow do
      begin
        FStopExecute := true;
        Exit(Stmt.ResponseException(ExceptClass(E.ClassType), E.Message));
      end;
      on E: Exception do
      begin
        if not Stmt.ExceptionReported then
          TSlimFixtureAccess.ReportUnexpectedException(E);
        Exit(Stmt.ResponseException(ExceptClass(E.ClassType), E.Message));
      end;
    end;
  finally
    Stmt.Free;
  end;
end;

function TSlimExecutor.Execute(ARawStmts: TSlimList): TSlimList;
begin
  Result := TSlimList.Create;
  try
    if Assigned(FLogger) then
      FLogger.EnterList(ARawStmts);

    FStopExecute := False;
    if FManageInstances and not Assigned(FContext.Instances) then
      FContext.SetInstances(TSlimFixtureDictionary.Create([doOwnsValues]), True);

    try
      for var Loop := 0 to ARawStmts.Count - 1 do
      begin
        var LRawStmt: TSlimEntry := ARawStmts[Loop];
        if LRawStmt is TSlimList then
        begin
          if Assigned(FLogger) then
            FLogger.LogInstruction(TSlimList(LRawStmt));
            
          var LStmtResult: TSlimList := ExecuteStmt(TSlimList(LRawStmt), FContext);
          if Assigned(LStmtResult) then
          begin
            if Assigned(FLogger) then
              FLogger.LogResult(LStmtResult);
            Result.Add(LStmtResult);
          end;
        end;
        if FStopExecute then
          Break;
      end;
    finally
      if Assigned(FLogger) then
        FLogger.ExitList(ARawStmts);
    end;
  except
    Result.Free;
    raise;
  end;
end;

end.
