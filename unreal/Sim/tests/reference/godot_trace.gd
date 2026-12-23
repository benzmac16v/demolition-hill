# SPDX-License-Identifier: GPL-3.0-or-later
# Drives the Godot game's sedan through the script that test_vehicle.cpp repeats,
# and prints the numbers that test compares with. To run it, copy it into the
# (imported) Godot project and:
#   godot --headless --fixed-fps 120 --path game --script res://godot_trace.gd
extends SceneTree

func _initialize(): run.call_deferred()
func ground():
	var g := StaticBody3D.new(); g.set_meta("dh_surface",1)
	var s := BoxShape3D.new(); s.size=Vector3(2000,2,2000)
	var c := CollisionShape3D.new(); c.shape=s; c.position.y=-1; g.add_child(c); root.add_child(g)
func drive(car,sec,t,b,s):
	for i in int(sec*120+0.5):
		car.set_driver_input(t,b,s,false)
		await physics_frame
		if (n % 60)==0: line(car)
		n+=1
var n=0
func line(car):
	var p=car.global_position
	print("T %.2f %.3f %.3f %.3f yaw %.2f v %.3f rpm %.0f g %d" % [n/120.0,p.x,p.y,p.z,rad_to_deg(car.global_basis.get_euler().y),car.linear_velocity.length(),car.get_engine_rpm(),car.get_gear()])
func run():
	ground()
	var car = load("res://scenes/vehicles/sedan.tscn").instantiate()
	car.position=Vector3(0,.8,0); root.add_child(car)
	await drive(car,1,0,0,0); await drive(car,4,1,0,0); await drive(car,3,.5,0,.5); await drive(car,2,0,.8,0)
	car.queue_free(); await physics_frame
	for ang in [0.0, 30.0, 90.0]:
		var w := StaticBody3D.new(); var pm:=PhysicsMaterial.new(); pm.friction=.25; pm.bounce=.15; w.physics_material_override=pm
		var s := BoxShape3D.new(); s.size=Vector3(60,1.45,.7); var c:=CollisionShape3D.new(); c.shape=s; c.position=Vector3(500,.4,-20); w.add_child(c); root.add_child(w)
		car = load("res://scenes/vehicles/sedan.tscn").instantiate()
		var hits=[]
		car.impacted.connect(func(p,nn,i,d): hits.append([snapped(p,Vector3.ONE*.01),roundi(i),snappedf(d,.01)]))
		car.transform=Transform3D(Basis(Vector3.UP,deg_to_rad(ang)),Vector3(500,.62,0)); root.add_child(car)
		car.linear_velocity=Vector3(0,0,-15)
		for i in 240: await physics_frame
		print("CRASH ",ang," ",hits," at ",car.global_position," z",range(10).map(func(z): return snappedf(car.get_zone_health(z),.1)))
		car.queue_free(); w.queue_free(); await physics_frame
	quit()
