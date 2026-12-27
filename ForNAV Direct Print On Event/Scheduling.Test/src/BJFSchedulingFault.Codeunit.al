namespace BradFullwood.ForNAV.Tests;

using BradFullwood.ForNAV.Core;

// TaskScheduler has no rejection stub. Bind only for the insertion under test.
codeunit 77609 "BJF Scheduling Fault"
{
    Access = Internal;
    EventSubscriberInstance = Manual;
    InherentPermissions = x;

    var
        Rejection: Text;
        FailNotification: Boolean;
        Notifications: Integer;
        ObservedError: Text;

    internal procedure Reject(MessageText: Text; ThrowOnNotification: Boolean)
    begin
        this.Rejection := MessageText;
        this.FailNotification := ThrowOnNotification;
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"BJF Task Scheduling", OnBeforeCreateScheduledTask, '', false, false)]
    local procedure "BJF Task Scheduling_OnBeforeCreateScheduledTask"()
    var
        InjectedErr: Label '%1', Locked = true, Comment = '%1 = synthetic scheduling error';
    begin
        Error(InjectedErr, this.Rejection);
    end;

    [EventSubscriber(ObjectType::Codeunit, Codeunit::"BJF Task Scheduling", OnScheduleTaskFailed, '', false, false)]
    local procedure "BJF Task Scheduling_OnScheduleTaskFailed"(var Rec: Record "BJF Print Buffer")
    var
        ObserverErr: Label 'Synthetic notification error.';
    begin
        this.Notifications += 1;
        this.ObservedError := Rec."Error Message";
        ClearLastError();
        if this.FailNotification then
            Error(ObserverErr);
    end;

    internal procedure AssertNotification(ExpectedError: Text)
    var
        NotificationErr: Label 'Expected one failure event with the stored scheduling error.';
    begin
        if (this.Notifications <> 1) or (this.ObservedError <> ExpectedError) then
            Error(NotificationErr);
    end;
}
